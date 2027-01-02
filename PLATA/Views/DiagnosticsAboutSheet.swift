import SwiftUI
import UIKit

/// v2.9.0 Camera-Body-Matched Skeuomorphic Single-Language Settings & Beta Diagnostics Sheet.
/// Shares the exact matte pebbled vulcanite leatherette, brushed satin titanium top plate,
/// slotted micro-screws, diamond-knurled toggle switches, and recessed glass readout windows of Ag47.
struct DiagnosticsAboutSheet: View {
    var detectedLensSummary: String = "13mm · 24mm · 77mm"
    var isQuickSnapMode = false
    var onSelectQuickSnap: ((Bool) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var storeManager: StoreManager
    @State private var showFeedback = false
    @State private var showPaywallPreview: Bool = false
    @AppStorage("ag47_founder_pro_panel_unlocked") private var founderProPanelUnlocked: Bool = false
    @State private var brandBadgeTapCount: Int = 0
    @State private var lastBrandBadgeTapAt: Date = .distantPast

    @ObservedObject private var soundEngine = SoundEngine.shared
    @ObservedObject private var hapticEngine = HapticEngine.shared
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    @State private var sessions: [LaunchSessionRecord] = []
    @State private var activeSessionId: String?
    @State private var expandedSessionId: String?
    @State private var shareItem: DiagnosticShareItem?
    @State private var reportFailure: FeedbackFailure?
    @State private var autoUploadErrors: Bool = LaunchDiagnosticsLogger.shared.autoUploadErrorsEnabled
    @State private var isUploadingReport: Bool = false
    @State private var uploadSuccessId: String?
    @State private var uploadErrorText: String?
    @State private var versionTapCount: Int = 0
    @State private var showCalibrationLab: Bool = false
    @State private var showDiagnosticsSubpage: Bool = false

    private var appVersion: String { LaunchDiagnosticsLogger.appVersion }
    private var buildNumber: String { LaunchDiagnosticsLogger.buildNumber }
    private var deviceModel: String { LaunchDiagnosticsLogger.deviceModel }
    private var iosVersion: String { LaunchDiagnosticsLogger.iosVersion }
    private var metalDeviceName: String {
        MonochromeEngine.shared.device?.name ?? LaunchDiagnosticsLogger.defaultMetalDeviceName
    }

    var body: some View {
        VStack(spacing: 0) {
            topBrushedTitaniumHeader

            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        recessedCameraNameplate
                        if StoreManager.paywallEnabled || founderProPanelUnlocked || storeManager.simulateFreeTierPreview {
                            proMembershipPanel
                        }
                        hardwareControlsPanel
                        appStoreReviewPanel
                        supportFeedbackPanel
                        supportPagePanel
                        diagnosticsSubpageEntryRow
                            .id("diagnostics_subpage_entry")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 26)
                }
                #if DEBUG
                .onAppear {
                    if ProcessInfo.processInfo.environment["PLATA_LAUNCH_SETTINGS_BOTTOM"] == "1" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            scrollProxy.scrollTo("diagnostics_subpage_entry", anchor: .bottom)
                        }
                    }
                    if ProcessInfo.processInfo.environment["PLATA_LAUNCH_SETTINGS_DIAG"] == "1" {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            showDiagnosticsSubpage = true
                        }
                    }
                }
                #endif
            }
        }
        .background(VulcaniteLeatheretteBackground(topSeam: false).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            reloadSessions()
        }
        .sheet(isPresented: $showDiagnosticsSubpage) {
            diagnosticsLogsSubpageSheet.feedbackOnFailure($reportFailure)
        }
        .sheet(isPresented: $showCalibrationLab) {
            ProCalibrationLabSheet()
                .environmentObject(recipeStore)
        }
        .sheet(isPresented: $showFeedback) { Ag47FeedbackSheet(origin: .settings) }
        .sheet(isPresented: $showPaywallPreview) {
            DarkroomPaywallSheet(context: .general)
                .environmentObject(storeManager)
        }
    }

    // MARK: - Ag47 PRO Entitlement & Beta Free-Tier Preview Panel

    private var proMembershipPanel: some View {
        let unlocked = storeManager.hasProAccess
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        CrimsonPilotDot(size: 6, glow: unlocked)
                        Text(unlocked ? l10n.tr("Ag47+ · 已解锁") : l10n.tr("Ag47 免费体验版"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                        if !unlocked {
                            Ag47ProMicroBadge(compact: true, showLock: true)
                        }
                    }
                    Text(unlocked
                         ? l10n.tr("全系 8 卷胶卷 · 6 片光学镜 · 无限暗房与装裱已启用")
                         : l10n.trf("暗房试印剩余 %d/%d 张 · 可免费预览全部 Ag47+ 效果", storeManager.remainingFreePrints, StoreManager.freeDarkroomTrialLimit))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PlataColors.dimEngraving)
                }

                Spacer(minLength: 6)

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showPaywallPreview = true
                } label: {
                    Text(unlocked ? l10n.tr("查看权益") : l10n.tr("解锁 Ag47+"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(
                            unlocked ? AnyShapeStyle(Color.white.opacity(0.10)) : AnyShapeStyle(PlataColors.crimsonAccent.opacity(0.92)),
                            in: Capsule()
                        )
                        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            if !StoreManager.paywallEnabled {
                panelDivider
                knurledToggleRow(
                    title: l10n.tr("模拟免费版视角"),
                    subtitle: l10n.tr("内测专用 · 开启后可实测所有 Ag+ 徽标与买断弹窗"),
                    isOn: Binding(
                        get: { storeManager.simulateFreeTierPreview },
                        set: { next in
                            storeManager.simulateFreeTierPreview = next
                            if next {
                                storeManager.resetSimulatedTrialPrints()
                            }
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                        }
                    )
                )
                panelDivider
                HStack {
                    Spacer()
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        withAnimation(.easeOut(duration: 0.2)) {
                            storeManager.simulateFreeTierPreview = false
                            founderProPanelUnlocked = false
                        }
                    } label: {
                        Text(l10n.tr("隐藏面板"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(red: 22.0 / 255.0, green: 23.0 / 255.0, blue: 27.0 / 255.0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    unlocked ? Color.white.opacity(0.11) : PlataColors.crimsonAccent.opacity(0.38),
                    lineWidth: 0.9
                )
        )
    }

    // MARK: - Brushed Satin Silver-Chrome Top Header Bar (Exact Match to Camera Top Plate)

    private var topBrushedTitaniumHeader: some View {
        let darkEngraving = Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0)
        return ZStack {
            // Centered "设置" title (strictly dead-center regardless of left brand badge / right close button widths)
            Text(l10n.tr("设置"))
                .font(.system(size: 15.5, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(darkEngraving)
                .shadow(color: Color.white.opacity(0.45), radius: 0.3, y: 0.7)

            HStack {
                // Top-left red-dot + Ag47 badge strictly matching Camera top plate
                // Silent 5-tap founder gate reveals/hides the Ag47+ beta preview panel without exposing it to regular testers.
                HStack(spacing: 5.5) {
                    CrimsonPilotDot(size: 7.5, glow: false, concave: true)
                    Text("Ag47")
                        .font(.system(size: 15.5, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(darkEngraving)
                        .shadow(color: Color.white.opacity(0.45), radius: 0.3, y: 0.7)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    let now = Date()
                    if now.timeIntervalSince(lastBrandBadgeTapAt) > 1.8 {
                        brandBadgeTapCount = 0
                    }
                    lastBrandBadgeTapAt = now
                    brandBadgeTapCount += 1
                    if brandBadgeTapCount >= 5 {
                        brandBadgeTapCount = 0
                        HapticEngine.shared.filmLoadConfirm()
                        SoundEngine.shared.playFilmLoad()
                        withAnimation(.easeOut(duration: 0.22)) {
                            let next = !founderProPanelUnlocked
                            founderProPanelUnlocked = next
                            if !next {
                                storeManager.simulateFreeTierPreview = false
                            }
                        }
                    }
                }

                Spacer(minLength: 8)

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    dismiss()
                } label: {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.88), Color(white: 0.68)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 28, height: 28)
                            .overlay(
                                Circle()
                                    .stroke(Color.black.opacity(0.45), lineWidth: 0.85)
                            )
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(darkEngraving)
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("关闭"))
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
        }
        .frame(height: 54)
        .background(SilverChromeTopPlateBackground())
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.92)).frame(height: 1.5)
        }
    }

    // MARK: - Recessed Engraved Camera Back Nameplate (5-Tap Hidden Calibration Lab)

    private var recessedCameraNameplate: some View {
        VStack(spacing: 4) {
            Text(l10n.tr("Ag47 银盐相机"))
                .font(.system(size: 16, weight: .bold))
                .tracking(-0.35)
                .foregroundStyle(PlataColors.engravedLabel)

            Text(l10n.trf("版本 %@ · 构建 %@", appVersion, buildNumber))
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(PlataColors.satinSilverMid)

            Text("\(deviceModel) · \(iosVersion.hasPrefix("iOS") ? iosVersion : "iOS \(iosVersion)") · \(metalDeviceName)")
                .font(.system(size: 10, weight: .regular, design: .monospaced))
                .foregroundStyle(PlataColors.dimEngraving)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 14)
        .background(
            LinearGradient(
                colors: [Color(white: 0.13), Color(white: 0.08)],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.32), Color.white.opacity(0.08), Color.black.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
        .shadow(color: .black.opacity(0.65), radius: 5, y: 2)
        .contentShape(Rectangle())
        .onTapGesture {
            versionTapCount += 1
            if versionTapCount >= 5 {
                versionTapCount = 0
                HapticEngine.shared.filmLoadConfirm()
                SoundEngine.shared.playFilmLoad()
                showCalibrationLab = true
            } else {
                HapticEngine.shared.dialTick()
            }
        }
    }

    // MARK: - Machined Anodized Hardware Controls Panel (Pure Single Language, Zero RAW/Focal/Volume Bloat)

    @AppStorage(QuickSnapStore.coatingKey) private var coatingEnabled = true

    private var hardwareControlsPanel: some View {
        VStack(spacing: 0) {
            if let onSelectQuickSnap {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.tr("拍摄模式"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PlataColors.engravedLabel)
                    }
                    Spacer(minLength: 8)
                    HStack(spacing: 2) {
                        ForEach([false, true], id: \.self) { isQuick in
                            let isSel = (isQuickSnapMode == isQuick)
                            Button {
                                guard !isSel else { return }
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playSwitchSnap()
                                onSelectQuickSnap(isQuick)
                            } label: {
                                HStack(spacing: 5) {
                                    if isSel && isQuick {
                                        Circle()
                                            .fill(PlataColors.crimsonReadout)
                                            .frame(width: 4.5, height: 4.5)
                                    }
                                    Text(l10n.tr(isQuick ? "快拍模式" : "标准模式"))
                                        .font(.system(size: 12, weight: isSel ? .semibold : .medium))
                                        .foregroundStyle(isSel ? Color.white : PlataColors.dimEngraving)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 12)
                                .frame(minHeight: 32)
                                .background {
                                    if isSel {
                                        SculptedKeyBackground(cornerRadius: 6.5, isDepressed: false, isCrimsonAccented: isQuick)
                                    } else {
                                        Color.clear
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSel ? .isSelected : [])
                        }
                    }
                    .padding(2.5)
                    .cncRecessedWell(cornerRadius: 8)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                panelDivider
            }
            knurledToggleRow(title: l10n.tr("光学镀膜目镜"), subtitle: "", isOn: $coatingEnabled)
            panelDivider
            knurledToggleRow(
                title: l10n.tr("机械音效"),
                subtitle: l10n.tr("快门、拨盘与滤镜机械声"),
                isOn: Binding(
                    get: { soundEngine.isSoundEnabled },
                    set: { newValue in
                        soundEngine.isSoundEnabled = newValue
                        HapticEngine.shared.switchSnap()
                        if newValue { SoundEngine.shared.playSwitchSnap() }
                        LaunchDiagnosticsLogger.shared.log(category: "Settings", "Sound Effects toggled: \(newValue ? "ON" : "OFF")")
                        reloadSessions()
                    }
                )
            )

            panelDivider

            knurledToggleRow(
                title: l10n.tr("精密触感"),
                subtitle: l10n.tr("棘轮刻度与快门阻尼反馈"),
                isOn: Binding(
                    get: { hapticEngine.isHapticsEnabled },
                    set: { newValue in
                        hapticEngine.isHapticsEnabled = newValue
                        if newValue { HapticEngine.shared.switchSnap() }
                        LaunchDiagnosticsLogger.shared.log(category: "Settings", "CoreHaptics toggled: \(newValue ? "ON" : "OFF")")
                        reloadSessions()
                    }
                )
            )

            panelDivider

            knurledToggleRow(
                title: l10n.tr("电子水平仪"),
                subtitle: l10n.tr("取景器水平归零微震提示"),
                isOn: Binding(
                    get: { opticalPrefs.horizonLevelEnabled },
                    set: { newValue in
                        opticalPrefs.horizonLevelEnabled = newValue
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        LaunchDiagnosticsLogger.shared.log(category: "Settings", "Horizon level toggled: \(newValue ? "ON" : "OFF")")
                        reloadSessions()
                    }
                )
            )

            panelDivider

            knurledToggleRow(
                title: l10n.tr("保留彩色原片"),
                subtitle: l10n.tr("拍摄时同步保存彩色原片至相册（关闭仅存黑白，暗房底片库不受影响）"),
                isOn: Binding(
                    get: { opticalPrefs.saveRawDNGToPhotos },
                    set: { newValue in
                        opticalPrefs.saveRawDNGToPhotos = newValue
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        LaunchDiagnosticsLogger.shared.log(category: "Settings", "Keep color original toggled: \(newValue ? "ON" : "OFF")")
                        reloadSessions()
                    }
                )
            )

            panelDivider

            // Landscape mode 3-way detent selector (不变 / 标准 / 进阶)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(l10n.tr("横屏"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)

                    Spacer(minLength: 8)

                    HStack(spacing: 2) {
                        orientationDetentKey(mode: .portrait, label: l10n.tr("不变"))
                        orientationDetentKey(mode: .standard, label: l10n.tr("标准"))
                        orientationDetentKey(mode: .auto, label: l10n.tr("进阶"))
                    }
                    .padding(2.5)
                    .cncRecessedWell(cornerRadius: 8)
                }
                Text(opticalPrefs.screenOrientationMode.localizedTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            panelDivider

            // CNC Knurled Horizontal Language Dial (globe icon + simultaneously visible native scripts so any speaker finds their language instantly!)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "globe")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PlataColors.satinSilverLight)
                    Text(l10n.tr("界面语言"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Spacer()
                    Text(l10n.language.nativeLabel)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.crimsonReadout)
                }

                // Recessed Dark-Gunmetal 66-Flute CNC Language Dial Strip
                ScrollViewReader { proxy in
                    ZStack(alignment: .top) {
                        // Subtle dark-gunmetal fluted ruler backdrop
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Canvas { ctx, size in
                                let step: CGFloat = 5.5
                                var x: CGFloat = 0
                                var idx = 0
                                while x < size.width {
                                    let isMajor = (idx % 4 == 0)
                                    ctx.fill(
                                        Path(CGRect(x: x, y: size.height - (isMajor ? 6 : 3.5), width: 1.2, height: isMajor ? 6 : 3.5)),
                                        with: .color(Color.white.opacity(isMajor ? 0.24 : 0.10))
                                    )
                                    x += step
                                    idx += 1
                                }
                            }
                            .frame(height: 8)
                            .allowsHitTesting(false)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(AppLanguage.allCases) { lang in
                                    let isSel = (l10n.language == lang)
                                    Button {
                                        if l10n.language != lang {
                                            HapticEngine.shared.dialTick()
                                            SoundEngine.shared.playDetentTick()
                                            l10n.language = lang
                                            LaunchDiagnosticsLogger.shared.log(category: "Settings", "Interface language changed to \(lang.rawValue)")
                                            reloadSessions()
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                                proxy.scrollTo(lang.id, anchor: .center)
                                            }
                                        }
                                    } label: {
                                        HStack(spacing: 4) {
                                            if isSel {
                                                Circle()
                                                    .fill(PlataColors.crimsonAccent)
                                                    .frame(width: 4.5, height: 4.5)
                                            }
                                            Text(lang == .system ? "AUTO" : lang.nativeLabel)
                                                .font(.system(size: 11.5, weight: isSel ? .bold : .medium, design: lang == .system ? .monospaced : .default))
                                                .foregroundStyle(isSel ? Color.white : PlataColors.dimEngraving)
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                        }
                                        .padding(.horizontal, 10)
                                        .frame(height: 30)
                                        .background {
                                            if isSel {
                                                SculptedKeyBackground(cornerRadius: 6.5, isDepressed: false, isCrimsonAccented: true)
                                            } else {
                                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                    .fill(Color.white.opacity(0.04))
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                                            .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
                                                    )
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .id(lang.id)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.top, 5)
                            .padding(.bottom, 9)
                        }
                    }
                    .frame(height: 44)
                    .cncRecessedWell(cornerRadius: 9)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            proxy.scrollTo(l10n.language.id, anchor: .center)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(
            LinearGradient(
                colors: [Color(white: 0.145), Color(white: 0.105)],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.06), Color.black.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.95
                )
        )
        .shadow(color: .black.opacity(0.70), radius: 6, y: 3)
    }

    private func orientationDetentKey(mode: ScreenOrientationMode, label: String) -> some View {
        let isSelected = opticalPrefs.screenOrientationMode == mode
        return Button {
            guard opticalPrefs.screenOrientationMode != mode else { return }
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            opticalPrefs.screenOrientationMode = mode
            OrientationController.shared.apply(mode, snapAutoToDevice: true)
            LaunchDiagnosticsLogger.shared.log(category: "Settings", "Screen orientation changed to \(mode.rawValue)")
            reloadSessions()
        } label: {
            ZStack(alignment: .topTrailing) {
                Text(label)
                    .font(.system(size: 11.5, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.white : PlataColors.dimEngraving)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background {
                        if isSelected {
                            SculptedKeyBackground(cornerRadius: 5.5, isDepressed: true)
                        }
                    }
                if isSelected {
                    Circle()
                        .fill(PlataColors.crimsonAccent)
                        .frame(width: 4.5, height: 4.5)
                        .padding(.top, 4)
                        .padding(.trailing, 4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func knurledToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2.5) {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            MachinedKnurledToggleSwitch(isOn: isOn)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Subtle Single-Line Diagnostics Sub-Page Entry & Dedicated Secondary Sheet

    private var diagnosticsSubpageEntryRow: some View {
        Button {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            reloadSessions()
            showDiagnosticsSubpage = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PlataColors.dimEngraving)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l10n.tr("诊断与日志"))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PlataColors.satinSilverLight)
                    Text(l10n.tr("异常自动上报、启动记录与问题上报"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PlataColors.dimEngraving)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var diagnosticsLogsSubpageSheet: some View {
        let darkEngraving = Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0)
        return VStack(spacing: 0) {
            ZStack {
                Text(l10n.tr("诊断与日志"))
                    .font(.system(size: 15.5, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(darkEngraving)
                    .shadow(color: Color.white.opacity(0.45), radius: 0.3, y: 0.7)

                HStack {
                    Spacer()
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        showDiagnosticsSubpage = false
                    } label: {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color(white: 0.88), Color(white: 0.68)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 28, height: 28)
                                .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 0.85))
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(darkEngraving)
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.tr("关闭"))
                }
                .padding(.trailing, 8)
            }
            .frame(height: 54)
            .background(SilverChromeTopPlateBackground())
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.92)).frame(height: 1.5)
            }

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    launchDiagnosticsPanel
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 22)
            }

            bottomMachinedActionDock
        }
        .background(VulcaniteLeatheretteBackground(topSeam: false).ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(fileURL: item.url)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Beta Launch Diagnostics & Recent 10 Sessions Panel (Recessed Dark Glass Well)

    private var launchDiagnosticsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(l10n.tr("启动诊断记录"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel)

                Spacer(minLength: 4)

                Text(l10n.tr("异常自动上报"))
                    .font(.system(size: 11))
                    .foregroundStyle(PlataColors.dimEngraving)

                MachinedKnurledToggleSwitch(
                    isOn: Binding(
                        get: { autoUploadErrors },
                        set: { newValue in
                            autoUploadErrors = newValue
                            LaunchDiagnosticsLogger.shared.autoUploadErrorsEnabled = newValue
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            reloadSessions()
                        }
                    )
                )
            }
            Text(l10n.tr("手动或开启自动上报仅发送结构化机型、系统大版本、GPU 与异常分类计数（不含照片、定位或自由日志）"))
                .font(.system(size: 10))
                .foregroundStyle(PlataColors.dimEngraving.opacity(0.88))
                .frame(maxWidth: .infinity, alignment: .leading)

            // Recessed optical-glass readout well containing up to 10 launch sessions
            VStack(spacing: 0) {
                if sessions.isEmpty {
                    Text(l10n.tr("暂无启动记录"))
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                } else {
                    ForEach(Array(sessions.prefix(10).enumerated()), id: \.element.id) { idx, session in
                        sessionWellRow(index: idx + 1, session: session)
                        if idx < min(sessions.count, 10) - 1 {
                            Rectangle()
                                .fill(Color.white.opacity(0.06))
                                .frame(height: 0.6)
                        }
                    }
                }
            }
            .background(Color(white: 0.055), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.black.opacity(0.95), Color.white.opacity(0.16)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.9
                    )
            )
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [Color(white: 0.14), Color(white: 0.10)],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.06), Color.black.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.95
                )
        )
        .shadow(color: .black.opacity(0.70), radius: 6, y: 3)
    }

    private func sessionWellRow(index: Int, session: LaunchSessionRecord) -> some View {
        let isExpanded = expandedSessionId == session.id
        let isCurrent = session.id == activeSessionId
        let hasError = session.errorCount > 0
        let hasWarning = session.warningCount > 0

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                HapticEngine.shared.dialTick()
                withAnimation(.easeInOut(duration: 0.16)) {
                    expandedSessionId = isExpanded ? nil : session.id
                }
            } label: {
                HStack(spacing: 8) {
                    Text("#\(index)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverMid)
                        .frame(width: 24, alignment: .leading)

                    Text(Self.sessionDateString(session.startedAt))
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(PlataColors.engravedLabel)

                    if isCurrent {
                        Text(l10n.tr("本次"))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(PlataColors.crimsonReadout)
                    }

                    Spacer(minLength: 4)

                    Circle()
                        .fill(
                            hasError
                                ? PlataColors.crimsonAccent
                                : (hasWarning ? Color(red: 0.92, green: 0.72, blue: 0.22) : Color(white: 0.45))
                        )
                        .frame(width: 6, height: 6)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(session.events.suffix(12)) { event in
                        Text("[\(event.category)] \(event.message)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(
                                event.level == .error
                                    ? PlataColors.crimsonReadout
                                    : (event.level == .warning ? Color(red: 0.95, green: 0.78, blue: 0.34) : PlataColors.dimEngraving)
                            )
                            .lineLimit(3)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
    }

    // MARK: - Bottom Brushed-Metal Action Dock

    private var bottomMachinedActionDock: some View {
        VStack(spacing: 8) {
            if let uploadSuccessId {
                Text(l10n.trf("已匿名上报 · 编号 #%@", uploadSuccessId))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
            } else if let statusError = uploadErrorText {
                Text(statusError)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PlataColors.crimsonReadout)
            }

            HStack(spacing: 10) {
                Button {
                    HapticEngine.shared.keyClick()
                    exportDiagnostics()
                } label: {
                    Text(l10n.tr("导出近 10 次记录"))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            LinearGradient(
                                colors: [Color(white: 0.84), Color(white: 0.64)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .stroke(Color.black.opacity(0.55), lineWidth: 0.9)
                        )
                }
                .buttonStyle(MachinedButtonStyle())

                Button {
                    guard !isUploadingReport else { return }
                    HapticEngine.shared.shutterRelease()
                    uploadDiagnosticsToCloud()
                } label: {
                    HStack(spacing: 7) {
                        if isUploadingReport {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(.white)
                                .scaleEffect(0.75)
                        } else {
                            CrimsonPilotDot(size: 7)
                        }
                        Text(isUploadingReport ? l10n.tr("上报中...") : l10n.tr("一键云端上报"))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        LinearGradient(
                            colors: [Color(white: 0.16), Color(white: 0.09)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .stroke(PlataColors.crimsonAccent.opacity(0.88), lineWidth: 1.3)
                    )
                }
                .buttonStyle(MachinedButtonStyle())
                .disabled(isUploadingReport)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .background(AnodizedDeckBackground(topHairline: true))
    }

    private var appStoreReviewPanel: some View {
        Button {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            AppReviewPrompter.shared.openAppStoreWriteReview()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "star")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                VStack(alignment: .leading, spacing: 2) {
                    Text(manualReviewButtonTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text("App Store · Ag47")
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(PlataColors.dimEngraving)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                LinearGradient(
                    colors: [Color(white: 0.14), Color(white: 0.095)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 0.7)
            )
        }
        .buttonStyle(MachinedButtonStyle())
    }

    /// [P1-2 修复] 统一接入 19 国语言统一词典，
    /// 消除原先硬编码 switch 仅覆盖 8 个语种、其余 10 个 CFBundleLocalizations 语种全部回退英文的本地化断层。
    private var manualReviewButtonTitle: String {
        l10n.tr("去 App Store 评个分")
    }

    /// 中立直达技术支持与反馈页面（严格遵守苹果 1.1.7 / 5.6.1，零情绪过滤、零好评闸门）。
    private var supportFeedbackPanel: some View {
        supportRow(title: l10n.tr("反馈给开发者"), detail: Ag47Feedback.address, icon: "paperplane", external: false) {
            showFeedback = true
        }
    }

    private var supportPagePanel: some View {
        supportRow(title: l10n.tr("问题反馈 / 技术支持"), detail: "ag47.foxlaoy.com/support", icon: "questionmark.circle", external: true) {
            AppReviewPrompter.shared.openSupportPage()
        }
    }

    private func supportRow(title: String, detail: String, icon: String, external: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text(detail)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                Spacer(minLength: 8)
                Image(systemName: external ? "arrow.up.right" : "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(PlataColors.dimEngraving)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                LinearGradient(
                    colors: [Color(white: 0.14), Color(white: 0.095)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 0.7)
            )
        }
        .buttonStyle(MachinedButtonStyle())
    }

    private var panelDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 0.7)
            .padding(.horizontal, 14)
    }

    private func reloadSessions() {
        activeSessionId = LaunchDiagnosticsLogger.shared.activeSessionId()
        sessions = LaunchDiagnosticsLogger.shared.recentSessions()
    }

    private func exportDiagnostics() {
        do {
            LaunchDiagnosticsLogger.shared.log(category: "Diagnostics", "User requested export of last 10 launch diagnostic sessions")
            let url = try LaunchDiagnosticsLogger.shared.exportLastTenLaunchesFile()
            reloadSessions()
            shareItem = DiagnosticShareItem(url: url)
        } catch {
            reportFailure = FeedbackFailure(.export, l10n.tr("导出失败，请重试"))
            reloadSessions()
        }
    }

    private func uploadDiagnosticsToCloud() {
        isUploadingReport = true
        uploadSuccessId = nil
        uploadErrorText = nil

        Task {
            do {
                let reportId = try await LaunchDiagnosticsLogger.shared.uploadLastTenLaunchesReport(triggerKind: "manual")
                await MainActor.run {
                    isUploadingReport = false
                    uploadSuccessId = reportId
                    HapticEngine.shared.filmLoadConfirm()
                    SoundEngine.shared.playFilmLoad()
                    reloadSessions()
                }
            } catch {
                await MainActor.run {
                    isUploadingReport = false
                    uploadErrorText = l10n.tr("上报失败，请检查网络或改用本地导出")
                    reloadSessions()
                }
            }
        }
    }

    private static func sessionDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - Legacy Mechanical Switch & Activity Share Sheet Wrapper

struct MechanicalCameraLeverSwitch: View {
    @ObservedObject private var l10n = PlataL10n.shared
    @Binding var isOn: Bool
    var reduceMotion: Bool = false
    let label: String

    var body: some View {
        MachinedKnurledToggleSwitch(isOn: $isOn)
            .accessibilityLabel(label)
            .accessibilityValue(isOn ? l10n.tr("已开启") : l10n.tr("已关闭"))
    }
}

private struct DiagnosticShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let fileURL: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let popover = controller.popoverPresentationController {
            popover.permittedArrowDirections = []
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
