import SwiftUI

/// Refined German-industrial micro-plaque badge indicating a PRO-locked item that remains 100% live-previewable.
/// Warm champagne-titanium engraved hairline on matte obsidian — zero garish gold crowns or oversized padlocks.
struct Ag47ProMicroBadge: View {
    var compact: Bool = false
    var showLock: Bool = false

    private let warmTitanium = Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0)

    var body: some View {
        HStack(spacing: compact ? 2 : 3) {
            if showLock {
                Image(systemName: "lock.fill")
                    .font(.system(size: compact ? 6.2 : 7.0, weight: .bold))
                    .foregroundStyle(warmTitanium)
            } else {
                Circle()
                    .fill(warmTitanium)
                    .frame(width: compact ? 3.2 : 3.8, height: compact ? 3.2 : 3.8)
            }
            Text("PRO")
                .font(.system(size: compact ? 7.0 : 7.8, weight: .heavy, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(warmTitanium)
        }
        .padding(.horizontal, compact ? 4.5 : 5.5)
        .padding(.vertical, compact ? 1.8 : 2.2)
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(warmTitanium.opacity(0.55), lineWidth: 0.65)
        )
        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
    }
}

/// Non-intrusive translucent live-viewfinder pill shown ONLY when a Free user is actively live-previewing
/// a PRO silver-gelatin emulsion or PRO specialty optical glass filter. Tap to unlock immediately.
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
                Ag47ProMicroBadge(compact: true, showLock: true)
                Text(label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                Text(l10n.tr("解锁拍下"))
                    .font(.system(size: 9.8, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(PlataColors.crimsonAccent.opacity(0.92), in: Capsule())
            }
            .padding(.leading, 6)
            .padding(.trailing, 5)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.76), in: Capsule())
            .overlay(Capsule().stroke(warmTitanium.opacity(0.45), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.55), radius: 5, y: 2)
        }
        .buttonStyle(.plain)
    }
}

/// Context-aware German precision industrial one-time buyout sheet for Ag47 PRO.
/// Zero subscription, single non-consumable SKU (`com.plata.darkroom.pro`), Family Sharing OFF.
struct DarkroomPaywallSheet: View {
    var context: Ag47PaywallContext = .general

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var l10n = PlataL10n.shared

    private let warmTitanium = Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0)

    private var localizedPriceLabel: String {
        if let prod = storeManager.product {
            return prod.displayPrice
        }
        let isZh = l10n.activeLocale == .zhHans || l10n.activeLocale == .zhHant
        return isZh ? "¥48" : "$9.99"
    }

    private var localizedRegularPriceLabel: String {
        let isZh = l10n.activeLocale == .zhHans || l10n.activeLocale == .zhHant
        return isZh ? "¥68" : "$14.99"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top anodized grab bar + close button
            HStack {
                HStack(spacing: 6) {
                    CrimsonPilotDot(size: 6.5, glow: true)
                    Text("Ag47 PRO")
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
                VStack(spacing: 14) {
                    // Context-Aware Hero Plaque
                    VStack(spacing: 8) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(warmTitanium)
                                .frame(width: 4.5, height: 4.5)
                            Text(context.pillTag)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(warmTitanium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .overlay(Capsule().stroke(warmTitanium.opacity(0.42), lineWidth: 0.7))

                        Text(context.headline)
                            .font(.system(size: 20, weight: .bold))
                            .tracking(-0.3)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)

                        Text(l10n.tr("彻底零订阅 · 无月费 · 无云端账号 · 81λ 线性物理银盐本地渲染"))
                            .font(.system(size: 11.5, weight: .medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .padding(.top, 2)

                    // Price & Trial Paper Box Card
                    VStack(spacing: 10) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(localizedPriceLabel)
                                .font(.system(size: 32, weight: .black, design: .monospaced))
                                .foregroundStyle(.white)
                            Text(l10n.trf("原价 %@", localizedRegularPriceLabel))
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .strikethrough(true, color: PlataColors.dimEngraving)
                                .foregroundStyle(PlataColors.dimEngraving)
                            Spacer()
                            Text(l10n.tr("一次性买断"))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(PlataColors.crimsonAccent.opacity(0.92), in: Capsule())
                        }

                        HStack(spacing: 8) {
                            CrimsonPilotDot(size: 5.5, glow: false)
                            Text(l10n.trf("暗房试印相纸盒 · 剩余 %d / %d 张", storeManager.remainingFreePrints, StoreManager.freeDarkroomTrialLimit))
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(PlataColors.satinSilverLight)
                            Spacer()
                            Text(l10n.tr("永久有效"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(warmTitanium)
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

                    // 4 High-Impact Grouped Entitlements (Covering All 7 PRO Capabilities)
                    VStack(alignment: .leading, spacing: 12) {
                        featureRow(
                            icon: "film.stack",
                            title: l10n.tr("全系 8 卷 81λ 银盐胶卷 + 6 片光学玻璃"),
                            detail: l10n.tr("解锁 5 款专业银盐胶卷（含 720nm INFRA 400、GRIT 3200）与 3 片特种滤镜（R25 暴风红 / BM 黑柔 / ST 星芒）")
                        )
                        dividerLine
                        featureRow(
                            icon: "dial.medium",
                            title: l10n.tr("无限机械暗房 · 自定义配方 · M1–M3 记忆档"),
                            detail: l10n.tr("无限量银盐冲印（局部加减光 / 4 种化学显影 / 硒暖调色），无限保存自定义配方回流相机滚轮，解锁全部 M1–M3 机身记忆档")
                        )
                        dividerLine
                        featureRow(
                            icon: "photo.artframe",
                            title: l10n.tr("7 款博物馆装裱 · 自由去除 • Ag47 标识"),
                            detail: l10n.tr("解锁手工锉边、135 齿孔、暗房黑卡、典藏双线、即影展片 5 款高阶装裱；可一键隐藏边框 • Ag47 厂牌落款或定制个人署名（满幅原图永远零水印）")
                        )
                        dividerLine
                        featureRow(
                            icon: "qrcode",
                            title: l10n.tr("专属 Ag47-R1 暗房配方卡与 7 阶色卡"),
                            detail: l10n.tr("双图流一键导出可扫码暗房配方卡与银盐影调色卡；扫码导入他人配方卡永久免费")
                        )
                    }
                    .padding(14)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .stroke(Color.white.opacity(0.11), lineWidth: 0.8)
                    )

                    if storeManager.simulateFreeTierPreview && !StoreManager.paywallEnabled {
                        Text(l10n.tr("当前为测试版「模拟免费视角」预览，点下方按钮将直接切回完整解锁态"))
                            .font(.system(size: 10.5, weight: .medium))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(warmTitanium.opacity(0.9))
                    }

                    if let err = storeManager.errorMessage {
                        Text(err)
                            .font(.system(size: 11))
                            .foregroundStyle(PlataColors.crimsonReadout)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }

            // Bottom Fixed Purchase CTA Dock
            VStack(spacing: 10) {
                Button {
                    HapticEngine.shared.shutterRelease()
                    SoundEngine.shared.playFilmLoad()
                    Task {
                        let ok = await storeManager.purchaseDarkroomPro()
                        if ok { dismiss() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if storeManager.isPurchasing {
                            ProgressView().tint(.white)
                        } else {
                            CrimsonPilotDot(size: 6, glow: false)
                            Text(l10n.trf("一次永久买断 · %@", localizedPriceLabel))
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

                HStack(spacing: 26) {
                    Button(l10n.tr("恢复购买")) {
                        HapticEngine.shared.keyClick()
                        Task {
                            await storeManager.restorePurchases()
                            if storeManager.hasProAccess { dismiss() }
                        }
                    }
                    Button(l10n.tr("继续免费试看")) {
                        HapticEngine.shared.keyClick()
                        dismiss()
                    }
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PlataColors.dimEngraving)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 16)
            .background(Color(red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 16.0 / 255.0))
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.7)
            }
        }
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(Color.white.opacity(0.07))
            .frame(height: 0.6)
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(warmTitanium)
                .frame(width: 24, height: 24)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 12.8, weight: .bold))
                    .foregroundStyle(PlataColors.engravedLabel)
                Text(detail)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(1.8)
            }
        }
    }
}
