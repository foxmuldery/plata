import StoreKit
import SwiftUI

/// Refined German-industrial micro-plaque badge indicating an Ag47+ locked item that remains 100% live-previewable.
/// Warm champagne-titanium engraved hairline on matte obsidian — zero garish gold crowns.
struct Ag47ProMicroBadge: View {
    var compact: Bool = false
    var showLock: Bool = false

    private let warmTitanium = Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0)

    var body: some View {
        HStack(spacing: compact ? 2 : 3) {
            if showLock {
                Image(systemName: "lock.fill")
                    .font(.system(size: compact ? 6.5 : 7.5, weight: .bold))
                    .foregroundStyle(warmTitanium)
            } else {
                Circle()
                    .fill(warmTitanium)
                    .frame(width: compact ? 3.2 : 3.8, height: compact ? 3.2 : 3.8)
            }
            Text("Ag+")
                .font(.system(size: compact ? 7.5 : 8.5, weight: .black, design: .monospaced))
                .tracking(compact ? 0.4 : 0.6)
                .foregroundStyle(warmTitanium)
        }
        .padding(.horizontal, compact ? 4.5 : 5.5)
        .padding(.vertical, compact ? 1.8 : 2.3)
        .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(warmTitanium.opacity(0.56), lineWidth: 0.65)
        )
    }
}

/// Sleek non-intrusive floating viewfinder pill shown when previewing an Ag47+ film or specialty glass filter.
struct Ag47ProPreviewFloatingPill: View {
    let label: String
    let onTapUnlock: () -> Void
    @ObservedObject private var l10n = PlataL10n.shared

    private let warmTitanium = Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0)

    var body: some View {
        Button {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            onTapUnlock()
        } label: {
            HStack(spacing: 6) {
                Ag47ProMicroBadge(compact: false, showLock: true)
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                Text(l10n.tr("解锁拍下"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2.5)
                    .background(PlataColors.crimsonAccent.opacity(0.94), in: Capsule())
            }
            .padding(.leading, 6)
            .padding(.trailing, 5)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.76), in: Capsule())
            .overlay(
                Capsule().stroke(warmTitanium.opacity(0.45), lineWidth: 0.7)
            )
            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }
}

/// Interactive visual showcase categories triggered by tapping any of the 4 rows in `DarkroomPaywallSheet`.
enum Ag47FeatureShowcaseKind: String, Identifiable {
    case filmsAndFilters
    case darkroomAndMemory
    case galleryMounts
    case recipeCard

    var id: String { rawValue }
}

/// Context-aware German precision industrial one-time buyout sheet for Ag47+.
/// Zero subscription, zero jargon, tappable visual showcase popups on every feature row.
struct DarkroomPaywallSheet: View {
    var context: Ag47PaywallContext = .general

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var l10n = PlataL10n.shared
    @State private var feedbackFailure: FeedbackFailure?
    @State private var activeShowcase: Ag47FeatureShowcaseKind? = nil
    @State private var showOfferCodeRedemption = false
    @State private var showCelebrationWelcome = false

    private let warmTitanium = Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0)
    private let champagneBrass = Color(red: 216.0 / 255.0, green: 184.0 / 255.0, blue: 120.0 / 255.0)

    private var showUnlockedState: Bool {
        storeManager.hasProAccess || showCelebrationWelcome
    }

    private var localizedPriceLabel: String { storeManager.product?.displayPrice ?? "…" }

    /// [P1-2 修复] 接入 19 国语言统一词典，确保 StoreKit 2 优惠码兑换入口在全部支持语种下母语化展示。
    private var redeemOfferLabel: String {
        l10n.tr("兑换优惠码")
    }

    private func triggerCelebrationWelcome() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            showCelebrationWelcome = true
        }
        SoundEngine.shared.playCelebrationPopper()
        HapticEngine.shared.celebrationBurst()
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // Top anodized header + close button
                HStack {
                    HStack(spacing: 6) {
                        if showUnlockedState {
                            Circle()
                                .fill(warmTitanium)
                                .frame(width: 6.5, height: 6.5)
                        } else {
                            CrimsonPilotDot(size: 6.5, glow: true)
                        }
                        Text("Ag47+")
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(PlataColors.engravedLabel)
                    }

                    Spacer()

                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(PlataColors.satinSilverLight)
                            .frame(width: 30, height: 30)
                            .background(SculptedKeyBackground(cornerRadius: 8))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.tr("关闭"))
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 4)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 13) {
                        // Context-Aware Hero Plaque (Switches cleanly to Celebration Welcome or Activated Benefits when unlocked)
                        let accentPill = warmTitanium
                        VStack(spacing: 7) {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(accentPill)
                                    .frame(width: 4.5, height: 4.5)
                                Text(
                                    showCelebrationWelcome
                                        ? l10n.tr("Ag47+ · 激活成功")
                                        : (showUnlockedState ? l10n.tr("Ag47+ · 已永久激活") : context.pillTag)
                                )
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(accentPill)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                (showUnlockedState ? Color(red: 31.0 / 255.0, green: 27.0 / 255.0, blue: 20.0 / 255.0) : Color.black.opacity(0.55)),
                                in: Capsule()
                            )
                            .overlay(Capsule().stroke(accentPill.opacity(showUnlockedState ? 0.56 : 0.42), lineWidth: 0.7))

                            Text(
                                showCelebrationWelcome
                                    ? l10n.tr("恭喜！欢迎加入 Ag47+")
                                    : (showUnlockedState ? l10n.tr("Ag47+ 全部权益已永久启用") : context.headline)
                            )
                            .font(.system(size: 19.5, weight: .bold))
                            .tracking(-0.3)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)

                            Text(
                                showCelebrationWelcome
                                    ? l10n.tr("全部高阶胶卷、光学滤镜与暗房装裱已永久解锁，现在即可直接体验：")
                                    : (showUnlockedState
                                        ? l10n.tr("无需再付款 · 零订阅 · 全部功能永久可用")
                                        : l10n.tr("一次付款永久使用 · 零订阅 · 无月费 · 纯本地离线处理"))
                            )
                            .font(.system(size: 11.5, weight: .medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(PlataColors.dimEngraving)
                        }
                        .padding(.top, 2)

                        // Status / Price Card
                        if showUnlockedState {
                            VStack(spacing: 9) {
                                HStack(alignment: .center, spacing: 8) {
                                    Text("Ag47+")
                                        .font(.system(size: 28, weight: .black))
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Text("✓ \(l10n.tr("已永久解锁"))")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Color(red: 22.0 / 255.0, green: 19.0 / 255.0, blue: 14.0 / 255.0))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(warmTitanium, in: Capsule())
                                }

                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(warmTitanium)
                                        .frame(width: 5.5, height: 5.5)
                                    Text(l10n.tr("全系 8 卷胶卷 · 6 片光学镜 · 无限暗房与装裱已启用"))
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(PlataColors.satinSilverLight)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .padding(14)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(red: 38.0 / 255.0, green: 32.0 / 255.0, blue: 22.0 / 255.0).opacity(0.84),
                                        Color(red: 21.0 / 255.0, green: 21.0 / 255.0, blue: 23.0 / 255.0)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(champagneBrass.opacity(0.48), lineWidth: 0.9)
                            )
                        } else {
                            VStack(spacing: 9) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(localizedPriceLabel)
                                        .font(.system(size: 32, weight: .black, design: .monospaced))
                                        .foregroundStyle(.white)
                                    Spacer()
                                    Text(l10n.tr("一次买断 · 永久有效"))
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8.5)
                                        .padding(.vertical, 4)
                                        .background(PlataColors.crimsonAccent.opacity(0.92), in: Capsule())
                                }

                                HStack(spacing: 8) {
                                    CrimsonPilotDot(size: 5.5, glow: false)
                                    Text(l10n.trf("免费版含 %d 张暗房试印（当前剩余 %d / %d 张）", StoreManager.freeDarkroomTrialLimit, storeManager.remainingFreePrints, StoreManager.freeDarkroomTrialLimit))
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(PlataColors.satinSilverLight)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.black.opacity(0.42), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .padding(14)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(red: 46.0 / 255.0, green: 20.0 / 255.0, blue: 22.0 / 255.0).opacity(0.72),
                                        Color(red: 22.0 / 255.0, green: 21.0 / 255.0, blue: 23.0 / 255.0)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 13, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .stroke(PlataColors.crimsonAccent.opacity(0.45), lineWidth: 0.9)
                            )
                        }

                        // 4 Tappable Plain-Language Feature Rows — actionable quick-start copy when unlocked/welcomed!
                        VStack(alignment: .leading, spacing: 0) {
                            HStack {
                                Text(
                                    showCelebrationWelcome
                                        ? l10n.tr("立刻试试这些已解锁功能")
                                        : (showUnlockedState ? l10n.tr("你已解锁以下全部功能") : l10n.tr("升级完整版包含以下功能"))
                                )
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(showUnlockedState ? warmTitanium : PlataColors.satinSilverMid)
                                Spacer()
                                Text(l10n.tr("点击任意项查看实拍图"))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(warmTitanium.opacity(0.86))
                            }
                            .padding(.horizontal, 14)
                            .padding(.top, 11)
                            .padding(.bottom, 8)

                            dividerLine

                            tappableFeatureRow(
                                kind: .filmsAndFilters,
                                icon: "film.stack",
                                title: l10n.tr("解锁全部 8 款黑白胶卷 + 6 片光学滤镜"),
                                detail: showUnlockedState
                                    ? l10n.tr("回取景器滑动胶卷轮或滤镜拨盘，立刻拍下红外 INFRA 400、粗粒 GRIT 3200 与 R25 红镜 / BM 黑柔 / ST 星芒")
                                    : l10n.tr("免费版含 3 卷 3 镜；升级新增 5 款高阶胶卷（含红外 INFRA 400、粗粒 GRIT 3200）与 3 片特效滤镜（R25 红镜 / BM 黑柔 / ST 星芒）")
                            )
                            dividerLine.padding(.horizontal, 14)
                            tappableFeatureRow(
                                kind: .darkroomAndMemory,
                                icon: "dial.medium",
                                title: l10n.tr("无限暗房精修 · 暗房调色配方 · M1–M3 记忆档"),
                                detail: showUnlockedState
                                    ? l10n.tr("5 张试印限制已解除，可不限次数精修导出；在暗房保存专属配方，或长按机身 M1–M3 存下常用配置")
                                    : l10n.tr("解除 5 张试印上限，不限次数精修导出；支持在暗房内无限保存个人调色配方一键复用，并解锁全部 3 组机身快捷记忆档")
                            )
                            dividerLine.padding(.horizontal, 14)
                            tappableFeatureRow(
                                kind: .galleryMounts,
                                icon: "photo.artframe",
                                title: l10n.tr("解锁全部 7 款画廊装裱 · 自定义个人署名"),
                                detail: showUnlockedState
                                    ? l10n.tr("导出时任选手工锉边、135 齿孔、暗房黑卡、典藏双线、即影展片 5 款新装裱，并可自定义署名或隐藏落款")
                                    : l10n.tr("在满幅与画廊白卡之外，新增 5 款展陈边框（手工锉边、135 齿孔、暗房黑卡、典藏双线、即影展片）；可在展签区添加个人署名与作品留言，也可一键隐藏边框 • Ag47 落款（满幅原图始终无水印）")
                            )
                            dividerLine.padding(.horizontal, 14)
                            tappableFeatureRow(
                                kind: .recipeCard,
                                icon: "barcode",
                                title: l10n.tr("生成暗房配方分享卡与 7 阶影调色卡"),
                                detail: showUnlockedState
                                    ? l10n.tr("在暗房导出页开启「配方分享卡」开关，随片生成 Ag47-R2 无二维码光学条配方卡与 7 阶色卡分享给好友")
                                    : l10n.tr("导出照片时可同步生成 Ag47-R2 无二维码光学条配方卡与色卡（识别导入他人配方卡始终免费，兼容旧版 QR 卡）")
                            )
                        }
                        .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(showUnlockedState ? champagneBrass.opacity(0.28) : Color.white.opacity(0.11), lineWidth: 0.8)
                        )

                        if !showUnlockedState && storeManager.simulateFreeTierPreview && !StoreManager.paywallEnabled {
                            Text(l10n.tr("当前为测试版「模拟免费视角」预览，点下方按钮将直接切回完整解锁态"))
                                .font(.system(size: 10.5, weight: .medium))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(warmTitanium.opacity(0.9))
                        }

                        if let err = storeManager.errorMessage, !showUnlockedState {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(PlataColors.crimsonReadout)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
                }

                // Bottom Fixed CTA Dock: Actionable Return/Start Shooting when unlocked, Purchase CTA when locked
                VStack(spacing: 10) {
                    if showUnlockedState {
                        Button {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            dismiss()
                        } label: {
                            Text(showCelebrationWelcome ? l10n.tr("开始创作") : l10n.tr("返回拍摄"))
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(
                                    LinearGradient(
                                        colors: showCelebrationWelcome
                                            ? [
                                                PlataColors.crimsonAccent,
                                                Color(red: 158.0 / 255.0, green: 24.0 / 255.0, blue: 32.0 / 255.0)
                                            ]
                                            : [
                                                Color(red: 40.0 / 255.0, green: 37.0 / 255.0, blue: 32.0 / 255.0),
                                                Color(red: 26.0 / 255.0, green: 25.0 / 255.0, blue: 27.0 / 255.0)
                                            ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(
                                            showCelebrationWelcome ? Color.white.opacity(0.24) : champagneBrass.opacity(0.45),
                                            lineWidth: 0.7
                                        )
                                )
                        }
                        .buttonStyle(MachinedButtonStyle())
                    } else {
                        Button {
                            HapticEngine.shared.shutterRelease()
                            SoundEngine.shared.playFilmLoad()
                            let wasUnlocked = storeManager.hasProAccess
                            Task {
                                let ok = await storeManager.purchaseDarkroomPro()
                                if ok && !wasUnlocked {
                                    triggerCelebrationWelcome()
                                } else if ok {
                                    dismiss()
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if storeManager.isPurchasing {
                                    ProgressView().tint(.white)
                                } else {
                                    CrimsonPilotDot(size: 6, glow: false)
                                    Text(storeManager.product == nil ? l10n.tr("商品信息加载中，请稍后重试。") : l10n.trf("一次永久买断 · %@", localizedPriceLabel))
                                        .font(.system(size: 15, weight: .bold))
                                }
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(
                                LinearGradient(
                                    colors: [
                                        PlataColors.crimsonAccent,
                                        Color(red: 158.0 / 255.0, green: 24.0 / 255.0, blue: 32.0 / 255.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.24), lineWidth: 0.7)
                            )
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.35), radius: 10, y: 4)
                        }
                        .buttonStyle(MachinedButtonStyle())
                        .disabled(storeManager.isPurchasing)

                        HStack(spacing: 18) {
                            Button(l10n.tr("恢复购买")) {
                                HapticEngine.shared.keyClick()
                                let wasUnlocked = storeManager.hasProAccess
                                Task {
                                    storeManager.errorMessage = nil
                                    await storeManager.restorePurchases()
                                    if let error = storeManager.errorMessage {
                                        feedbackFailure = FeedbackFailure(.restore, error)
                                        return
                                    }
                                    if storeManager.hasProAccess && !wasUnlocked {
                                        triggerCelebrationWelcome()
                                    } else if storeManager.hasProAccess {
                                        dismiss()
                                    } else {
                                        feedbackFailure = FeedbackFailure(.restore, l10n.tr("未找到可恢复的购买"))
                                    }
                                }
                            }
                            Button(redeemOfferLabel) {
                                HapticEngine.shared.keyClick()
                                showOfferCodeRedemption = true
                            }
                            Button(l10n.tr("继续免费试看")) {
                                HapticEngine.shared.keyClick()
                                dismiss()
                            }
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(PlataColors.dimEngraving)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 16)
                .background(Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 16.0 / 255.0))
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.7)
                }
            }

            if showCelebrationWelcome {
                Ag47CelebrationConfettiView()
                    .allowsHitTesting(false)
            }
        }
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .feedbackOnFailure($feedbackFailure)
        .sheet(item: $activeShowcase) { kind in
            Ag47FeatureShowcaseSheet(kind: kind)
        }
        .offerCodeRedemption(isPresented: $showOfferCodeRedemption) { _ in
            let wasUnlocked = storeManager.hasProAccess
            Task {
                await storeManager.refreshEntitlements()
                if storeManager.hasProAccess && !wasUnlocked {
                    triggerCelebrationWelcome()
                } else if storeManager.hasProAccess {
                    dismiss()
                }
            }
        }
        #if DEBUG
        .onAppear {
            if ProcessInfo.processInfo.environment["PLATA_LAUNCH_CELEBRATION"] == "1" {
                showCelebrationWelcome = true
            }
            if let code = ProcessInfo.processInfo.environment["PLATA_LAUNCH_SHOWCASE"],
               let parsed = Ag47FeatureShowcaseKind(rawValue: code),
               activeShowcase == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    activeShowcase = parsed
                }
            }
        }
        #endif
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 0.6)
    }

    private func tappableFeatureRow(
        kind: Ag47FeatureShowcaseKind,
        icon: String,
        title: String,
        detail: String
    ) -> some View {
        Button {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            activeShowcase = kind
        } label: {
            HStack(alignment: .top, spacing: 11) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(warmTitanium)
                        .frame(width: 26, height: 26)
                        .background(
                            (showUnlockedState ? warmTitanium.opacity(0.13) : Color.white.opacity(0.05)),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(warmTitanium.opacity(showUnlockedState ? 0.44 : 0.24), lineWidth: 0.6)
                        )
                    if showUnlockedState {
                        Image(systemName: "checkmark")
                            .font(.system(size: 6.5, weight: .black))
                            .foregroundStyle(Color(red: 22.0 / 255.0, green: 19.0 / 255.0, blue: 14.0 / 255.0))
                            .frame(width: 11, height: 11)
                            .background(warmTitanium, in: Circle())
                            .overlay(Circle().stroke(PlataColors.recessedWell, lineWidth: 1.2))
                            .offset(x: 3, y: 3)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 12.6, weight: .bold))
                            .foregroundStyle(PlataColors.engravedLabel)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        HStack(spacing: 2) {
                            Text(l10n.tr("效果图"))
                                .font(.system(size: 9.5, weight: .semibold))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(warmTitanium.opacity(0.90))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(warmTitanium.opacity(0.11), in: Capsule())
                    }
                    Text(detail)
                        .font(.system(size: 10.8, weight: .regular))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(1.6)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct Ag47CelebrationConfettiView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate: Date = Date()

    private struct Particle {
        let startXFrac: CGFloat
        let vx: CGFloat
        let vy: CGFloat
        let gravity: CGFloat
        let drag: CGFloat
        let width: CGFloat
        let height: CGFloat
        let baseAngle: Double
        let spinDegPerSec: Double
        let color: Color
        let delaySec: Double
    }

    private let particles: [Particle] = {
        let palette: [Color] = [
            Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0),
            PlataColors.crimsonAccent,
            Color(red: 216.0 / 255.0, green: 184.0 / 255.0, blue: 120.0 / 255.0),
            Color(red: 230.0 / 255.0, green: 228.0 / 255.0, blue: 222.0 / 255.0),
            Color(red: 243.0 / 255.0, green: 221.0 / 255.0, blue: 176.0 / 255.0)
        ]
        var seed: UInt64 = 47073
        func nextUnit() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0x7FFFFFFF) / Double(0x7FFFFFFF)
        }
        return (0..<52).map { idx in
            let fromLeft = idx % 2 == 0
            let spreadDeg = fromLeft ? (-66.0 + nextUnit() * 52.0) : (-166.0 + nextUnit() * 52.0)
            let rad = spreadDeg * .pi / 180.0
            let speed = 300.0 + nextUnit() * 360.0
            return Particle(
                startXFrac: CGFloat(fromLeft ? (0.05 + nextUnit() * 0.08) : (0.87 + nextUnit() * 0.08)),
                vx: CGFloat(cos(rad) * speed),
                vy: CGFloat(sin(rad) * speed),
                gravity: CGFloat(420.0 + nextUnit() * 180.0),
                drag: CGFloat(0.72 + nextUnit() * 0.35),
                width: CGFloat(4.5 + nextUnit() * 5.0),
                height: CGFloat(8.5 + nextUnit() * 7.5),
                baseAngle: nextUnit() * 360.0,
                spinDegPerSec: (nextUnit() > 0.5 ? 1.0 : -1.0) * (160.0 + nextUnit() * 300.0),
                color: palette[idx % palette.count],
                delaySec: nextUnit() * 0.12
            )
        }
    }()

    var body: some View {
        if reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation) { timeline in
                let elapsed = timeline.date.timeIntervalSince(startDate)
                Canvas { ctx, size in
                    guard elapsed < 2.45 else { return }
                    let originY = size.height * 0.15
                    for p in particles {
                        let t = elapsed - p.delaySec
                        guard t > 0 else { continue }
                        let damp = 1.0 / (1.0 + Double(p.drag) * t)
                        let dx = Double(p.vx) * t * damp
                        let dy = Double(p.vy) * t * damp + 0.5 * Double(p.gravity) * t * t
                        let x = Double(size.width * p.startXFrac) + dx
                        let y = Double(originY) + dy
                        guard y < Double(size.height) + 40 else { continue }
                        let fade = max(0.0, 1.0 - max(0.0, (t - 1.45) / 0.90))
                        guard fade > 0.01 else { continue }
                        let tumble = abs(cos(t * 7.5 + p.baseAngle))
                        let h = p.height * CGFloat(0.28 + 0.72 * tumble)
                        var localCtx = ctx
                        localCtx.translateBy(x: x, y: y)
                        localCtx.rotate(by: .degrees(p.baseAngle + p.spinDegPerSec * t))
                        let rect = CGRect(x: -p.width / 2, y: -h / 2, width: p.width, height: h)
                        localCtx.fill(Path(rect), with: .color(p.color.opacity(fade * 0.92)))
                    }
                }
            }
            .onAppear {
                startDate = Date()
            }
        }
    }
}

// MARK: - Interactive Real-Rendered Visual Showcase Detail Sheet (4 Sub-Feature Galleries)

struct Ag47FeatureShowcaseSheet: View {
    let kind: Ag47FeatureShowcaseKind

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var l10n = PlataL10n.shared
    @State private var renderedFilmThumbs: [String: UIImage] = [:]
    @State private var renderedFilterThumbs: [OpticalColorFilter: UIImage] = [:]
    @State private var renderedToneThumbs: [PaperToning: UIImage] = [:]
    @State private var mounts: MountShowcase?
    @State private var renderedRecipeCard: UIImage? = nil
    @State private var renderedPrintThumb: UIImage? = nil

    private let warmTitanium = Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0)

    private var sheetTitle: String {
        switch kind {
        case .filmsAndFilters:   return l10n.tr("5 款高阶胶卷 + 3 片特效滤镜")
        case .darkroomAndMemory: return l10n.tr("无限暗房精修与 M1–M3 记忆档")
        case .galleryMounts:     return l10n.tr("5 款画廊装裱与自定义个人署名")
        case .recipeCard:        return l10n.tr("暗房配方分享卡与 7 阶色卡")
        }
    }

    private var sheetSubtitle: String {
        switch kind {
        case .filmsAndFilters:   return l10n.tr("以下均为 Ag47 引擎实时渲染的真实成像效果预览")
        case .darkroomAndMemory: return l10n.tr("不限次数精细调色、保存暗房专属配方一键复用、3 组快捷键一键切换")
        case .galleryMounts:     return l10n.tr("以下为 5 款 Ag47+ 展陈装裱及无落款展陈的真实成片效果")
        case .recipeCard:        return l10n.tr("导出照片时可附带一张 Ag47-R2 无二维码光学条与 7 阶色卡配方海报")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Ag47ProMicroBadge(compact: true)
                        Text(sheetTitle)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    Text(sheetSubtitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                Spacer(minLength: 8)
                Button {
                    HapticEngine.shared.keyClick()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .frame(width: 30, height: 30)
                        .background(SculptedKeyBackground(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.7)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    switch kind {
                    case .filmsAndFilters:
                        filmsAndFiltersContent
                    case .darkroomAndMemory:
                        darkroomAndMemoryContent
                    case .galleryMounts:
                        galleryMountsContent
                    case .recipeCard:
                        recipeCardContent
                    }
                }
                .padding(16)
            }
        }
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .task(id: kind) {
            await renderShowcaseAssets()
        }
    }

    // MARK: - 1. Films & Specialty Filters Visual Gallery

    private var filmsAndFiltersContent: some View {
        let proStocks = FilmStock.builtInStocks.filter { !StoreManager.freeBuiltInStockIds.contains($0.id) }
        let proFilters: [(OpticalColorFilter, String, String)] = [
            (.r25, "filter_disc_r25", l10n.tr("蓝天压至暴风墨黑，建筑与云层反差极强")),
            (.bm,  "filter_disc_bm",  l10n.tr("柔化夜灯与高光晕染，保留暗部干净银盐质感")),
            (.st,  "filter_disc_st",  l10n.tr("夜景路灯与金属反光自然生出四芒光学星辉"))
        ]

        return VStack(alignment: .leading, spacing: 16) {
            sectionHeader(l10n.tr("5 款 Ag47+ 专属黑白胶卷"))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(proStocks) { stock in
                    VStack(alignment: .leading, spacing: 7) {
                        ZStack(alignment: .bottomTrailing) {
                            if let img = renderedFilmThumbs[stock.id] {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(height: 148)
                                    .clipped()
                            } else {
                                Color(white: 0.10).frame(height: 148)
                                    .overlay(ProgressView().tint(.white.opacity(0.5)))
                            }
                            if let boxImg = UIImage(named: stock.studioBoxAssetName) {
                                Image(uiImage: boxImg)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 54, height: 42)
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color.white.opacity(0.28), lineWidth: 0.6))
                                    .shadow(color: .black.opacity(0.7), radius: 4, y: 2)
                                    .padding(6)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(stock.code)
                                    .font(.system(size: 11.5, weight: .black, design: .monospaced))
                                    .foregroundStyle(.white)
                                Text(stock.displayName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(warmTitanium)
                                    .lineLimit(1)
                            }
                            Text(stock.summary)
                                .font(.system(size: 10))
                                .foregroundStyle(PlataColors.dimEngraving)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 4)
                        .padding(.bottom, 4)
                    }
                    .padding(6)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.7))
                }
            }

            sectionHeader(l10n.tr("3 片 Ag47+ 特效光学滤镜"))

            VStack(spacing: 10) {
                ForEach(proFilters, id: \.0.rawValue) { item in
                    let (flt, assetName, desc) = item
                    HStack(spacing: 12) {
                        ZStack(alignment: .bottomLeading) {
                            if let img = renderedFilterThumbs[flt] {
                                Image(uiImage: img)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 116, height: 92)
                                    .clipped()
                            } else {
                                Color(white: 0.10).frame(width: 116, height: 92)
                                    .overlay(ProgressView().tint(.white.opacity(0.5)))
                            }
                            if let discImg = UIImage(named: assetName) {
                                Image(uiImage: discImg)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 34, height: 34)
                                    .shadow(color: .black.opacity(0.8), radius: 3, y: 1)
                                    .padding(4)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(flt.localizedTitle)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.white)
                                Ag47ProMicroBadge(compact: true)
                            }
                            Text(desc)
                                .font(.system(size: 11))
                                .foregroundStyle(PlataColors.dimEngraving)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.7))
                }
            }
        }
    }

    // MARK: - 2. Darkroom Toning, Custom Recipes & M1-M3 Memory Banks

    private var darkroomAndMemoryContent: some View {
        let tones: [(PaperToning, String, String)] = [
            (.silver,   l10n.tr("纯银中性"), l10n.tr("清澈纯净黑白层次")),
            (.selenium, l10n.tr("硒调深黑"), l10n.tr("冷润黑位更具立体感")),
            (.warm,     l10n.tr("暖调相纸"), l10n.tr("温润奶油纸基与棕调"))
        ]
        return VStack(alignment: .leading, spacing: 16) {
            sectionHeader(l10n.tr("暗房相纸调色与无限精修对比"))

            HStack(spacing: 8) {
                ForEach(tones, id: \.0.rawValue) { item in
                    let (tone, title, note) = item
                    VStack(spacing: 6) {
                        if let img = renderedToneThumbs[tone] {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(height: 152)
                                .clipped()
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        } else {
                            Color(white: 0.10).frame(height: 152)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(ProgressView().tint(.white.opacity(0.5)))
                        }
                        Text(title)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                        Text(note)
                            .font(.system(size: 9.5))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(6)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.7))
                }
            }

            sectionHeader(l10n.tr("M1–M3 机身记忆档 · 一键切换整套拍摄参数"))

            VStack(spacing: 8) {
                memoryPreviewRow("M1", free: true,  spec: "STREET 400 · 35mm · UV · 0.0EV")
                memoryPreviewRow("M2", free: false, spec: "INFRA 400 · 28mm · R25 · -0.7EV")
                memoryPreviewRow("M3", free: false, spec: "GRIT 3200 · 50mm · BM · +0.3EV")
            }
            .padding(12)
            .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.7))

            sectionHeader(l10n.tr("无限暗房专属调色配方"))
            Text(l10n.tr("在暗房微调高光、暗部、反差、颗粒与调色后，可存为暗房专属配方，随时在暗房内一键复用到任意底片或生成分享卡（不混入相机物理胶卷）。"))
                .font(.system(size: 11.5))
                .foregroundStyle(PlataColors.dimEngraving)
                .lineSpacing(2)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    private func memoryPreviewRow(_ slot: String, free: Bool, spec: String) -> some View {
        HStack(spacing: 10) {
            Text(slot)
                .font(.system(size: 12, weight: .black, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: 30, height: 24)
                .background(free ? Color.white.opacity(0.14) : PlataColors.crimsonAccent.opacity(0.85), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(spec)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(PlataColors.engravedLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            if free {
                Text(l10n.tr("免费"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(PlataColors.dimEngraving)
            } else {
                Ag47ProMicroBadge(compact: true)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - 3. 5 Gallery Mounts + Brand Plaque ON/OFF Comparison

    private var galleryMountsContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(l10n.tr("5 款 Ag47+ 博物馆展陈装裱"))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(MountShowcase.styles) { mat in
                    VStack(spacing: 5) {
                        if let img = mounts?.thumbnails[mat] {
                            Image(uiImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(height: 112)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        } else {
                            Color(white: 0.10).frame(height: 112)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(ProgressView().tint(.white.opacity(0.5)))
                        }
                        HStack(spacing: 3) {
                            Text(mat.shortZh)
                                .font(.system(size: 10.2, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Ag47ProMicroBadge(compact: true)
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.7))
                }
            }

            sectionHeader(l10n.tr("边框个人署名与隐藏落款对比（满幅原图始终无水印）"))

            HStack(spacing: 10) {
                plaqueCompareCard(image: mounts?.withBrand, title: l10n.tr("免费版 · 保留 • Ag47 落款"))
                plaqueCompareCard(image: mounts?.clean, title: l10n.tr("Ag47+ · 添加个人署名 / 隐藏落款"))
            }
        }
    }

    private func plaqueCompareCard(image: UIImage?, title: String) -> some View {
        VStack(spacing: 6) {
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Color(white: 0.10).frame(height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(ProgressView().tint(.white.opacity(0.5)))
            }
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(PlataColors.engravedLabel)
                .multilineTextAlignment(.center)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.7))
    }

    // MARK: - 4. Real Rendered Archival Recipe Card Preview

    private var recipeCardContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(l10n.tr("双图流一键输出：洁净成片 + Ag47-R2 配方分享卡"))

            HStack(spacing: 10) {
                VStack(spacing: 6) {
                    if let img = renderedPrintThumb {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(height: 235)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    } else {
                        Color(white: 0.10).frame(height: 235)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(ProgressView().tint(.white.opacity(0.5)))
                    }
                    Text(l10n.tr("图 1 · 洁净银盐成片"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                VStack(spacing: 6) {
                    if let card = renderedRecipeCard {
                        Image(uiImage: card)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(height: 235)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    } else {
                        Color(white: 0.10).frame(height: 235)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(ProgressView().tint(.white.opacity(0.5)))
                    }
                    Text(l10n.tr("图 2 · Ag47-R2 配方分享卡"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(warmTitanium)
                }
                .frame(maxWidth: .infinity)
                .padding(8)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }

            Text(l10n.tr("发小红书 / Instagram 划两张图时，首图保持干净无字，第二张附带本张照片的胶卷、滤镜、暗房参数与 Ag47-R2 无二维码光学条；好友从相册导入即可一键复刻同款影调（兼容旧版 QR 卡，导入始终免费）。"))
                .font(.system(size: 11.5))
                .foregroundStyle(PlataColors.dimEngraving)
                .lineSpacing(2)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        HStack(spacing: 6) {
            CrimsonPilotDot(size: 5.5, glow: false)
            Text(text)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(.white)
        }
    }

    // MARK: - Fast Offscreen GPU Visual Rendering (zero binary bloat, 100% authentic outputs!)

    @MainActor
    private func renderShowcaseAssets() async {
        let day = UIImage(named: "SampleReferencePhoto") ?? PlataStarterPhoto.create()
        let renderer = ShowcaseRenderer()
        func preview(_ source: UIImage, _ config: MonochromeRenderConfig, edge: Int = 440) async -> UIImage? {
            guard !Task.isCancelled else { return nil }
            let image = await renderer.preview(source, config, edge: edge)
            return Task.isCancelled ? nil : image
        }

        switch kind {
        case .filmsAndFilters:
            let night = UIImage(named: "SampleNightReferencePhoto") ?? day
            let proStocks = FilmStock.builtInStocks.filter { !StoreManager.freeBuiltInStockIds.contains($0.id) }
            for stock in proStocks {
                if renderedFilmThumbs[stock.id] == nil {
                    let cfg = MonochromeRenderConfig(params: stock.params, filter: .off, grainSeed: 19.0)
                    if let img = await preview(day, cfg) {
                        renderedFilmThumbs[stock.id] = img
                    }
                }
            }
            let baseStock = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[0]
            for (flt, src) in [(OpticalColorFilter.r25, day), (.bm, night), (.st, night)] {
                if renderedFilterThumbs[flt] == nil {
                    let cfg = MonochromeRenderConfig(params: baseStock.params, filter: flt, grainSeed: 23.0)
                    if let img = await preview(src, cfg) {
                        renderedFilterThumbs[flt] = img
                    }
                }
            }

        case .darkroomAndMemory:
            let baseStock = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[0]
            for tone in [PaperToning.silver, .selenium, .warm] {
                if renderedToneThumbs[tone] == nil {
                    var p = baseStock.params
                    p.toning = tone
                    if tone == .selenium { p.grade = 1.2; p.shadows = -0.8 }
                    if tone == .warm { p.highlights = 0.6; p.shadows = 0.5 }
                    let cfg = MonochromeRenderConfig(params: p, filter: .off, grainSeed: 29.0)
                    if let img = await preview(day, cfg) {
                        renderedToneThumbs[tone] = img
                    }
                }
            }

        case .galleryMounts:
            guard mounts == nil else { return }
            let result = await Task.detached(priority: .userInitiated) {
                MountShowcase(source: day)
            }.value
            if !Task.isCancelled { mounts = result }

        case .recipeCard:
            let baseStock = FilmStock.builtInStocks.first(where: { $0.id == "infra_400" }) ?? FilmStock.builtInStocks[0]
            let cfg = MonochromeRenderConfig(params: baseStock.params, filter: .off, grainSeed: 37.0)
            if renderedPrintThumb == nil {
                renderedPrintThumb = await preview(day, cfg, edge: 540)
            }
            if renderedRecipeCard == nil {
                let payload = PlataRecipePayload(
                    name: baseStock.displayName,
                    baseStockId: baseStock.id,
                    filter: .off,
                    params: baseStock.params
                )
                guard !Task.isCancelled else { return }
                let print = renderedPrintThumb ?? day
                let card = await Task.detached(priority: .userInitiated) {
                    DarkroomRecipeCardRenderer.renderCard(payload: payload, previewPrint: print)
                }.value
                if !Task.isCancelled { renderedRecipeCard = card }
            }
        }
    }
}

/// The seven examples differ only in their paper and plaque. Keep the shared
/// full-bleed image local so reopening a showcase never reuses another recipe.
struct MountShowcase: Sendable {
    static let styles: [PrintMatStyle] = [.filedCarrier, .filmStrip, .obsidianMat, .doubleRule, .instantPlate]
    let thumbnails: [PrintMatStyle: UIImage]
    let withBrand: UIImage
    let clean: UIImage

    init?(source: UIImage) {
        let stock = FilmStock.builtInStocks.first { $0.id == "street_400" } ?? FilmStock.builtInStocks[0]
        var params = stock.params
        params.matStyle = .fullBleed
        params.addDarkroomBorder = false
        let config = MonochromeRenderConfig(params: params, filter: .off, grainSeed: 31)
        let engine = MonochromeEngine.shared
        guard let print = engine.renderFinalPrint(source: source, format: .threeFour, config: config, longEdge: 520) else {
            return nil
        }
        let plaque = ExhibitionPlaqueSpec(
            showFilmInfo: true, showTonalSwatches: true, showBrandStamp: true,
            stockCode: stock.code, filterCode: "UV", toningCode: "SILVER", dateStamp: "2026.12.10"
        )
        func mount(_ style: PrintMatStyle, _ spec: ExhibitionPlaqueSpec) -> UIImage {
            engine.applyExhibitionMount(print, ratio: EaselFormat.threeFour.ratio, toning: params.toning,
                                        matStyle: style, plaque: spec)
        }
        thumbnails = Dictionary(uniqueKeysWithValues: Self.styles.map { ($0, mount($0, plaque)) })
        withBrand = mount(.museumMat, plaque)
        var custom = plaque
        custom.showBrandStamp = false
        custom.artistNote = "EDITION 01/10"
        clean = mount(.museumMat, custom)
    }
}


/// Consecutive film and filter examples use the same input with different settings.
actor ShowcaseRenderer {
    private let cache = SourceTextureCache()

    func preview(_ source: UIImage, _ config: MonochromeRenderConfig, edge: Int) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        return MonochromeEngine.shared.renderFinalPrint(
            source: source, format: .threeFour, config: config, longEdge: edge, sourceCache: cache
        )
    }
}
