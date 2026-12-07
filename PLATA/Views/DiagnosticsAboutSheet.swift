import SwiftUI
import UIKit

/// Classical German precision darkroom Diagnostics & About sheet.
/// Displays hardware/Metal telemetry, mechanical audio & haptic toggles,
/// the latest 10 launch sessions, and one-tap diagnostic report export via UIActivityViewController.
struct DiagnosticsAboutSheet: View {
    var detectedLensSummary: String = "13mm · 24mm · 77mm"
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var recipeStore: RecipeStore

    @ObservedObject private var soundEngine = SoundEngine.shared
    @ObservedObject private var hapticEngine = HapticEngine.shared
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    @State private var sessions: [LaunchSessionRecord] = []
    @State private var activeSessionId: String?
    @State private var expandedSessionId: String?
    @State private var shareItem: DiagnosticShareItem?
    @State private var exportErrorMessage: String?
    @State private var autoUploadErrors: Bool = LaunchDiagnosticsLogger.shared.autoUploadErrorsEnabled
    @State private var isUploadingReport: Bool = false
    @State private var uploadSuccessId: String?
    @State private var uploadErrorText: String?
    @State private var versionTapCount: Int = 0
    @State private var showCalibrationLab: Bool = false
    @State private var showRawPipelineGuide: Bool = false

    private var appVersion: String { LaunchDiagnosticsLogger.appVersion }
    private var buildNumber: String { LaunchDiagnosticsLogger.buildNumber }
    private var deviceModel: String { LaunchDiagnosticsLogger.deviceModel }
    private var iosVersion: String { LaunchDiagnosticsLogger.iosVersion }
    private var metalDeviceName: String {
        MonochromeEngine.shared.device?.name ?? LaunchDiagnosticsLogger.defaultMetalDeviceName
    }

    var body: some View {
        VStack(spacing: 0) {
            topChromeBar

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    nameplateSection
                    instrumentFeedbackSection
                    launchSessionsSection
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 22)
            }

            exportFooterDock
        }
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onAppear {
            reloadSessions()
        }
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(fileURL: item.url)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showCalibrationLab) {
            ProCalibrationLabSheet()
                .environmentObject(recipeStore)
        }
        .sheet(isPresented: $showRawPipelineGuide) {
            RawPipelineGuideSheet {
                reloadSessions()
            }
        }
    }

    // MARK: - Top Bar

    private var topChromeBar: some View {
        VStack(spacing: 8) {
            Capsule()
                .fill(PlataColors.satinSilverDark)
                .frame(width: 36, height: 4)
                .padding(.top, 10)

            HStack {
                Text(l10n.tr("机身设置与诊断"))
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .tracking(1.0)
                    .foregroundStyle(PlataColors.dimEngraving)

                Spacer()

                Button {
                    HapticEngine.shared.keyClick()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                        .frame(width: 30, height: 30)
                        .background(PlataColors.recessedWell, in: Circle())
                        .overlay(Circle().stroke(PlataColors.satinSilverDark, lineWidth: 0.9))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("关闭"))
            }
            .padding(.horizontal, 18)
        }
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.08))
                .frame(height: 0.8)
        }
    }

    // MARK: - Nameplate & Hardware Telemetry

    private var nameplateSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                Circle()
                    .fill(PlataColors.crimsonAccent)
                    .frame(width: 8, height: 8)
                    .shadow(color: PlataColors.crimsonAccent.opacity(0.55), radius: 3)

                VStack(alignment: .leading, spacing: 1) {
                    Text("AG47")
                        .font(.system(size: 22, weight: .semibold, design: .monospaced))
                        .tracking(5.0)
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text("SILVER GELATIN · MONOCHROME")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(PlataColors.dimEngraving)
                }

                Spacer()

                Button {
                    versionTapCount += 1
                    HapticEngine.shared.dialTick()
                    if versionTapCount >= 5 {
                        versionTapCount = 0
                        HapticEngine.shared.filmLoadConfirm()
                        SoundEngine.shared.playFilmLoad()
                        showCalibrationLab = true
                    }
                } label: {
                    HStack(spacing: 5) {
                        if recipeStore.hasCalibrationOverrides {
                            Circle()
                                .fill(PlataColors.crimsonAccent)
                                .frame(width: 5, height: 5)
                        }
                        Text("v\(appVersion) (Build \(buildNumber))")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(PlataColors.satinSilverLight)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(PlataColors.satinSilverDark.opacity(0.9), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 0) {
                specRow(label: "HARDWARE", value: deviceModel)
                hairlineDivider
                specRow(label: "SYSTEM", value: iosVersion)
                hairlineDivider
                specRow(label: "METAL GPU", value: metalDeviceName)
                hairlineDivider
                specRow(
                    label: "SPECTRAL",
                    value: MonochromeEngine.shared.isSpectralAtlasLoaded
                        ? (opticalPrefs.spectralEngineEnabled ? "81-λ (380–780 nm) · sRGB ICC" : "3-CH Custom Override · sRGB ICC")
                        : "3-CH Linear Fallback"
                )
                hairlineDivider
                specRow(
                    label: "LENSES",
                    value: "\(detectedLensSummary) · \(opticalPrefs.focalLengthMode.shortBadge)"
                )
                hairlineDivider
                specRow(
                    label: "PIPELINE",
                    value: "\(opticalPrefs.hardwarePipelineTier.rawValue) · \(opticalPrefs.screenOrientationMode.rawValue)"
                )
                hairlineDivider
                specRow(
                    label: "PAPER BOX",
                    value: l10n.t(.paperBoxLabel)
                )
            }
            .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(PlataColors.satinSilverDark.opacity(0.85), lineWidth: 0.9)
            )
        }
        .padding(14)
        .background(
            LinearGradient(
                colors: [PlataColors.anodizedDeckTop.opacity(0.75), PlataColors.anodizedDeckBot],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.11), lineWidth: 0.9)
        )
    }

    private func specRow(label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(PlataColors.dimEngraving)
                .frame(width: 76, alignment: .leading)

            Text(value)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(PlataColors.engravedLabel)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8.5)
    }

    // MARK: - Mechanical Audio & Haptics Toggles

    private var instrumentFeedbackSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(en: "TACTILE & ACOUSTICS", zh: l10n.tr("机身反馈开关"))

            VStack(spacing: 0) {
                toggleRow(
                    icon: soundEngine.isSoundEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill",
                    title: l10n.tr("机械音效"),
                    subtitle: l10n.tr("Sound Effects · 快门、拨盘与滤镜声"),
                    isOn: Binding(
                        get: { soundEngine.isSoundEnabled },
                        set: { newValue in
                            soundEngine.isSoundEnabled = newValue
                            HapticEngine.shared.switchSnap()
                            if newValue { SoundEngine.shared.playSwitchSnap() }
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Settings",
                                level: .info,
                                "Sound Effects toggled: \(newValue ? "ON" : "OFF")"
                            )
                            reloadSessions()
                        }
                    )
                )

                hairlineDivider

                toggleRow(
                    icon: hapticEngine.isHapticsEnabled ? "waveform.path.ecg" : "hand.raised.slash",
                    title: l10n.tr("精密触感"),
                    subtitle: l10n.tr("CoreHaptics · 棘轮刻度与快门机械阻尼"),
                    isOn: Binding(
                        get: { hapticEngine.isHapticsEnabled },
                        set: { newValue in
                            hapticEngine.isHapticsEnabled = newValue
                            if newValue {
                                HapticEngine.shared.switchSnap()
                            }
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Settings",
                                level: .info,
                                "CoreHaptics toggled: \(newValue ? "ON" : "OFF")"
                            )
                            reloadSessions()
                        }
                    )
                )

                hairlineDivider

                toggleRow(
                    icon: "speaker.plus.fill",
                    title: l10n.tr("实体音量键盲拍快门"),
                    subtitle: l10n.tr("Volume Shutter · 街头按音量加/减键零延迟击发快门"),
                    isOn: Binding(
                        get: { opticalPrefs.volumeShutterEnabled },
                        set: { newValue in
                            opticalPrefs.volumeShutterEnabled = newValue
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Settings",
                                level: .info,
                                "Volume shutter toggled: \(newValue ? "ON" : "OFF")"
                            )
                            reloadSessions()
                        }
                    )
                )

                hairlineDivider

                toggleRow(
                    icon: "level",
                    title: l10n.tr("陀螺仪电子水平仪"),
                    subtitle: l10n.tr("Optical Horizon · 取景器中线 ±1° 归零微震动与语音提示"),
                    isOn: Binding(
                        get: { opticalPrefs.horizonLevelEnabled },
                        set: { newValue in
                            opticalPrefs.horizonLevelEnabled = newValue
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Settings",
                                level: .info,
                                "Horizon level toggled: \(newValue ? "ON" : "OFF")"
                            )
                            reloadSessions()
                        }
                    )
                )

                hairlineDivider

                orientationModeRow

                hairlineDivider

                focalLengthModeRow

                hairlineDivider

                HStack(spacing: 12) {
                    Image(systemName: "cpu")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .frame(width: 24)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(l10n.tr("硬件自适应采集管线"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(PlataColors.engravedLabel)
                        Text(opticalPrefs.hardwarePipelineTier.localizedSummary)
                            .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 8)

                    Text(opticalPrefs.hardwarePipelineTier.shortBadge)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(
                            opticalPrefs.hardwarePipelineTier == .flagshipAdaptive
                                ? Color(red: 1.0, green: 0.84, blue: 0.04)
                                : PlataColors.satinSilverLight
                        )
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(PlataColors.satinSilverDark, lineWidth: 0.8)
                        )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)

                hairlineDivider

                Button {
                    l10n.language = l10n.language.next()
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    LaunchDiagnosticsLogger.shared.log(category: "Settings", "Interface language changed to \(l10n.language.rawValue)")
                    reloadSessions()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "globe")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(PlataColors.satinSilverLight)
                            .frame(width: 24)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.t(.languageTitle))
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(PlataColors.engravedLabel)
                            Text(l10n.language.nativeLabel)
                                .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(PlataColors.dimEngraving)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Text(l10n.language.shortBadge)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(PlataColors.satinSilverDark, lineWidth: 0.8)
                            )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.trf("语言 · %@", l10n.language.nativeLabel))

                if opticalPrefs.hardwarePipelineTier == .flagshipAdaptive {
                    hairlineDivider

                    toggleRow(
                        icon: "square.stack.3d.down.right.fill",
                        title: l10n.tr("相册同步保留 DNG 底片"),
                        subtitle: l10n.tr("旗舰机型单拍线性 RAW 时配对写入无损 DNG"),
                        isOn: Binding(
                            get: { opticalPrefs.saveRawDNGToPhotos },
                            set: { newValue in
                                opticalPrefs.saveRawDNGToPhotos = newValue
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playSwitchSnap()
                                LaunchDiagnosticsLogger.shared.log(
                                    category: "Settings",
                                    level: .info,
                                    "Paired RAW DNG Photos saving: \(newValue ? "ON" : "OFF")"
                                )
                                reloadSessions()
                            }
                        )
                    )
                }

                hairlineDivider

                toggleRow(
                    icon: "icloud.and.arrow.up",
                    title: l10n.tr("自动匿名上报错误日志"),
                    subtitle: l10n.tr("遇到报错或内存警告时自动匿名上传近 10 次记录（0照片/0定位/0身份）"),
                    isOn: Binding(
                        get: { autoUploadErrors },
                        set: { newValue in
                            autoUploadErrors = newValue
                            LaunchDiagnosticsLogger.shared.autoUploadErrorsEnabled = newValue
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Settings",
                                level: .info,
                                "Auto-upload anonymous error diagnostics: \(newValue ? "ON" : "OFF")"
                            )
                            reloadSessions()
                        }
                    )
                )
            }
            .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(PlataColors.satinSilverDark, lineWidth: 0.9)
            )
        }
    }

    private var focalLengthModeRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "camera.metering.center.weighted")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(l10n.tr("焦段滚轮预设模式"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text(opticalPrefs.focalLengthMode.localizedTitle)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 6) {
                ForEach(FocalLengthMode.allCases) { mode in
                    let isSelected = opticalPrefs.focalLengthMode == mode
                    Button {
                        guard opticalPrefs.focalLengthMode != mode else { return }
                        opticalPrefs.focalLengthMode = mode
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        LaunchDiagnosticsLogger.shared.log(
                            category: "Settings",
                            level: .info,
                            "Focal length preset mode changed to \(mode.rawValue)"
                        )
                        reloadSessions()
                    } label: {
                        Text(mode.shortBadge)
                            .font(.system(size: 11.5, weight: isSelected ? .bold : .medium, design: .monospaced))
                            .foregroundStyle(isSelected ? Color.white : PlataColors.dimEngraving)
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(
                                isSelected ? PlataColors.crimsonAccent.opacity(0.88) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(Color.black.opacity(0.50), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.7)
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var orientationModeRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.portrait.rotate")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 3) {
                    Text(l10n.tr("横屏操作界面模式"))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text(opticalPrefs.screenOrientationMode.localizedTitle)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            HStack(spacing: 6) {
                ForEach(ScreenOrientationMode.allCases) { mode in
                    orientationSegmentButton(for: mode)
                }
            }
            .padding(4)
            .background(Color.black.opacity(0.50), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.7)
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private func orientationSegmentButton(for mode: ScreenOrientationMode) -> some View {
        let isSelected = opticalPrefs.screenOrientationMode == mode
        let topCol = isSelected ? Color(red: 0.24, green: 0.25, blue: 0.28) : Color.black.opacity(0.35)
        let botCol = isSelected ? Color(red: 0.14, green: 0.15, blue: 0.18) : Color.black.opacity(0.25)
        let borderCol = isSelected ? PlataColors.satinSilverLight.opacity(0.55) : Color.white.opacity(0.08)
        return Button {
            guard opticalPrefs.screenOrientationMode != mode else { return }
            opticalPrefs.screenOrientationMode = mode
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            LaunchDiagnosticsLogger.shared.log(
                category: "Settings",
                level: .info,
                "Screen orientation mode selected: \(mode.rawValue)"
            )
            reloadSessions()
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(isSelected ? PlataColors.crimsonAccent : PlataColors.satinSilverDark.opacity(0.35))
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: isSelected ? PlataColors.crimsonAccent.opacity(0.65) : .clear, radius: 2.5)
                Text(mode.shortBadge)
                    .font(.system(size: 11, weight: isSelected ? .bold : .medium, design: .monospaced))
                    .foregroundStyle(isSelected ? Color.white : PlataColors.dimEngraving)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(LinearGradient(colors: [topCol, botCol], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(borderCol, lineWidth: isSelected ? 0.9 : 0.6)
            )
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(
        icon: String,
        title: String,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isOn.wrappedValue ? PlataColors.satinSilverLight : PlataColors.dimEngraving)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            MechanicalCameraLeverSwitch(isOn: isOn, reduceMotion: reduceMotion, label: title)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Recent Launch Sessions List (Up to 10)

    private var launchSessionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionHeader(en: "LAUNCH LOGS", zh: l10n.tr("近 10 次启动记录"))
                Spacer()
                Text("\(sessions.count)/10")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(PlataColors.satinSilverMid)
            }

            if sessions.isEmpty {
                VStack(spacing: 6) {
                    Text("NO SESSIONS RECORDED")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                    Text(l10n.tr("启动后的系统与相机诊断事件将自动归档于此"))
                        .font(.system(size: 11))
                        .foregroundStyle(PlataColors.dimEngraving.opacity(0.85))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(PlataColors.satinSilverDark, lineWidth: 0.9)
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                        sessionRow(index: index, session: session)
                        if index < sessions.count - 1 {
                            hairlineDivider
                        }
                    }
                }
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(PlataColors.satinSilverDark, lineWidth: 0.9)
                )
            }
        }
    }

    private func sessionRow(index: Int, session: LaunchSessionRecord) -> some View {
        let isCurrent = session.id == activeSessionId
        let isExpanded = expandedSessionId == session.id

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                HapticEngine.shared.dialTick()
                if reduceMotion {
                    expandedSessionId = isExpanded ? nil : session.id
                } else {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        expandedSessionId = isExpanded ? nil : session.id
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(isCurrent ? PlataColors.crimsonAccent : PlataColors.satinSilverDark)
                            .frame(width: 6, height: 6)
                        Text(String(format: "#%02d", index + 1))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(isCurrent ? PlataColors.engravedLabel : PlataColors.dimEngraving)
                    }
                    .frame(width: 36, alignment: .leading)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.sessionDateString(session.startedAt))
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(PlataColors.engravedLabel)

                        HStack(spacing: 6) {
                            Text("v\(session.appVersion) (\(session.buildNumber))")
                            Text("·")
                            Text(l10n.trf("%@ 事件", "\(session.events.count)"))
                        }
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(PlataColors.dimEngraving)
                    }

                    Spacer(minLength: 6)

                    sessionStatusBadge(session: session)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                VStack(alignment: .leading, spacing: 5) {
                    let previewEvents = Array(session.events.suffix(6))
                    ForEach(previewEvents) { event in
                        HStack(alignment: .top, spacing: 6) {
                            Text(String(format: "+%dms", event.elapsedMs))
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(PlataColors.dimEngraving)
                                .frame(width: 52, alignment: .trailing)

                            Text(event.level.rawValue)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundStyle(colorForLevel(event.level))
                                .frame(width: 36, alignment: .leading)

                            Text("[\(event.category)] \(event.message)")
                                .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(PlataColors.engravedLabel.opacity(0.9))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if session.events.count > 6 {
                        Text(l10n.trf("… 共 %@ 条记录，导出 TXT 可查看完整时间线", "\(session.events.count)"))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .padding(.top, 2)
                .background(Color.black.opacity(0.28))
            }
        }
    }

    @ViewBuilder
    private func sessionStatusBadge(session: LaunchSessionRecord) -> some View {
        if session.errorCount > 0 {
            Text("\(session.errorCount) ERR")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(PlataColors.crimsonAccent, in: Capsule())
        } else if session.warningCount > 0 {
            Text("\(session.warningCount) WARN")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(PlataColors.pitchBlack)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(PlataColors.satinSilverLight, in: Capsule())
        } else {
            Text("OK")
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(PlataColors.satinSilverMid)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.06), in: Capsule())
                .overlay(Capsule().stroke(PlataColors.satinSilverDark, lineWidth: 0.7))
        }
    }

    private func colorForLevel(_ level: DiagnosticLevel) -> Color {
        switch level {
        case .error:   return PlataColors.crimsonReadout
        case .warning: return PlataColors.satinSilverLight
        case .info:    return PlataColors.satinSilverLight
        case .debug:   return PlataColors.dimEngraving
        }
    }

    // MARK: - Export Footer Dock

    private var exportFooterDock: some View {
        VStack(spacing: 8) {
            if let uploadSuccessId {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                    Text(l10n.trf("已匿名上报 · 编号 #%@", uploadSuccessId))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(PlataColors.satinSilverDark, lineWidth: 0.8)
                )
            } else if let statusError = uploadErrorText ?? exportErrorMessage {
                Text(statusError)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(PlataColors.crimsonReadout)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 10) {
                Button {
                    HapticEngine.shared.keyClick()
                    exportDiagnostics()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(l10n.tr("本地导出 TXT"))
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(PlataColors.engravedLabel)
                    .frame(height: 48)
                    .padding(.horizontal, 14)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(PlataColors.satinSilverDark, lineWidth: 0.9)
                    )
                }
                .buttonStyle(.plain)

                Button {
                    guard !isUploadingReport else { return }
                    HapticEngine.shared.shutterRelease()
                    uploadDiagnosticsToCloud()
                } label: {
                    HStack(spacing: 8) {
                        if isUploadingReport {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(.white)
                                .scaleEffect(0.8)
                        } else {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        Text(isUploadingReport ? l10n.tr("正在上传匿名诊断...") : l10n.tr("一键上报给开发者"))
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(
                        LinearGradient(
                            colors: [
                                PlataColors.crimsonAccent,
                                PlataColors.crimsonAccent.opacity(0.86)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isUploadingReport)
            }

            Text(l10n.tr("仅上传匿名技术日志（设备型号、耗时与报错），绝不含照片、定位或个人身份"))
                .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                .foregroundStyle(PlataColors.dimEngraving)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(AnodizedDeckBackground())
    }

    // MARK: - Helpers

    private func sectionHeader(en: String, zh: String) -> some View {
        HStack(spacing: 6) {
            Text(en)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(1.3)
                .foregroundStyle(PlataColors.satinSilverMid)
            Text("·")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(PlataColors.satinSilverDark)
            Text(zh)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(PlataColors.dimEngraving)
        }
    }

    private var hairlineDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 0.8)
    }

    private func reloadSessions() {
        activeSessionId = LaunchDiagnosticsLogger.shared.activeSessionId()
        sessions = LaunchDiagnosticsLogger.shared.recentSessions()
    }

    private func exportDiagnostics() {
        exportErrorMessage = nil
        do {
            LaunchDiagnosticsLogger.shared.log(
                category: "Diagnostics",
                level: .info,
                "User requested export of last 10 launch diagnostic sessions"
            )
            let url = try LaunchDiagnosticsLogger.shared.exportLastTenLaunchesFile()
            reloadSessions()
            shareItem = DiagnosticShareItem(url: url)
        } catch {
            exportErrorMessage = "导出失败：\(error.localizedDescription)"
            LaunchDiagnosticsLogger.shared.log(
                category: "Diagnostics",
                level: .error,
                "Failed to export launch diagnostic report: \(error.localizedDescription)"
            )
            reloadSessions()
        }
    }

    private func uploadDiagnosticsToCloud() {
        isUploadingReport = true
        uploadSuccessId = nil
        uploadErrorText = nil
        exportErrorMessage = nil

        Task {
            do {
                let reportId = try await LaunchDiagnosticsLogger.shared.uploadLastTenLaunchesReport(
                    triggerKind: "manual"
                )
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
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Diagnostics",
                        level: .warning,
                        "Manual cloud diagnostics upload failed: \(error.localizedDescription)"
                    )
                    reloadSessions()
                }
            }
        }
    }

    private static func sessionDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
}

// MARK: - Classical Mechanical Camera Slide-Lever Switch (Leica M / Hasselblad Escutcheon + Crimson Enamel Dot)

struct MechanicalCameraLeverSwitch: View {
    @ObservedObject private var l10n = PlataL10n.shared
    @Binding var isOn: Bool
    var reduceMotion: Bool = false
    let label: String

    var body: some View {
        Button {
            if reduceMotion {
                isOn.toggle()
            } else {
                withAnimation(.spring(response: 0.18, dampingFraction: 0.78)) {
                    isOn.toggle()
                }
            }
        } label: {
            ZStack {
                // Outer CNC chamfered anodized gunmetal escutcheon plate
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.16), Color(white: 0.09)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 64, height: 30)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.22), Color.black.opacity(0.90)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.9
                            )
                    )

                // Deeply milled rectangular mechanical track slot (Leica / Braun recessed trough)
                ZStack(alignment: isOn ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(Color(white: 0.035))
                        .frame(width: 56, height: 22)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .stroke(
                                    LinearGradient(
                                        colors: [Color.black.opacity(0.95), Color.white.opacity(0.14)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.8
                                )
                        )

                    // Left recessed crimson enamel index dot (exposed when armed/ON) & Right hollow steel ring (exposed when OFF)
                    HStack {
                        ZStack {
                            Circle()
                                .fill(PlataColors.crimsonAccent)
                                .frame(width: 6.5, height: 6.5)
                                .shadow(color: PlataColors.crimsonAccent.opacity(0.65), radius: 2.5)
                            Circle()
                                .fill(Color.white.opacity(0.35))
                                .frame(width: 2.0, height: 2.0)
                                .offset(x: -1.1, y: -1.1)
                        }
                        .opacity(isOn ? 1.0 : 0.0)
                        .padding(.leading, 9)

                        Spacer()

                        Circle()
                            .stroke(Color.white.opacity(0.28), lineWidth: 1.0)
                            .frame(width: 6.0, height: 6.0)
                            .opacity(isOn ? 0.0 : 1.0)
                            .padding(.trailing, 9)
                    }
                    .frame(width: 56, height: 22)

                    // Machined brushed-silver 4-rib vertical grip sliding lever block
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: isOn
                                    ? [Color(white: 0.88), Color(white: 0.72), Color(white: 0.56)]
                                    : [Color(white: 0.34), Color(white: 0.24), Color(white: 0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 26, height: 18)
                        .overlay {
                            HStack(spacing: 2.2) {
                                ForEach(0..<4, id: \.self) { _ in
                                    HStack(spacing: 0) {
                                        Rectangle()
                                            .fill(Color.black.opacity(isOn ? 0.42 : 0.58))
                                            .frame(width: 1.0, height: 11)
                                        Rectangle()
                                            .fill(Color.white.opacity(isOn ? 0.45 : 0.14))
                                            .frame(width: 0.7, height: 11)
                                    }
                                }
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .stroke(
                                    LinearGradient(
                                        colors: [Color.white.opacity(isOn ? 0.65 : 0.22), Color.black.opacity(0.80)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.75
                                )
                        )
                        .shadow(color: .black.opacity(0.85), radius: 2.2, x: isOn ? -1.5 : 1.5, y: 1.2)
                        .padding(.horizontal, 2)
                }
            }
            .frame(minWidth: 64, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? l10n.tr("已开启") : l10n.tr("已关闭"))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Native UIActivityViewController Wrapper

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
