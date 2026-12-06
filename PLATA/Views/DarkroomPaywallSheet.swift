import SwiftUI

/// Clean, honest, zero-subscription one-time Darkroom unlock sheet.
struct DarkroomPaywallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var l10n = PlataL10n.shared

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 18) {
                Capsule()
                    .fill(PlataColors.satinSilverDark)
                    .frame(width: 36, height: 4)
                    .padding(.top, 10)

                VStack(spacing: 6) {
                    Text(l10n.tr("AG47 · 47号银独立暗房"))
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text(l10n.tr("相机快拍永久免费 · 随箱附赠 24 张暗房试印相纸 · 一次买断绝无订阅"))
                        .font(.system(size: 12.5))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(PlataColors.satinSilverLight)
                }

                // Mechanical Paper Box Status Plaque
                HStack(spacing: 10) {
                    CrimsonPilotDot(size: 7)
                    Text("PAPER BOX · 剩余 \(storeManager.remainingFreePrints) / \(StoreManager.freeDarkroomTrialLimit) 张试印相纸")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .cncRecessedWell(cornerRadius: 9)

                VStack(alignment: .leading, spacing: 12) {
                    featureRow(icon: "dial.medium", title: l10n.tr("无限量银盐相纸冲印"), detail: l10n.tr("永久补充暗房相纸盒，高光/低光/反差/颗粒、4 套显影工艺与局部遮挡加光无限制导出"))
                    featureRow(icon: "qrcode", title: l10n.tr("自定义胶片配方与配方卡"), detail: l10n.tr("存回主相机滚轮出门快拍，并生成离线二维码配方卡一键双图分享"))
                    featureRow(icon: "photo.artframe", title: l10n.tr("纯银 / 硒调 / 暖调装裱"), detail: l10n.tr("博物馆卡纸与手工锉边黑框，导入任意相册底片零水印重冲"))
                }
                .padding(16)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(PlataColors.satinSilverDark, lineWidth: 1))

                if let err = storeManager.errorMessage {
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(PlataColors.crimsonAccent)
                }

                Button {
                    HapticEngine.shared.shutterRelease()
                    Task {
                        let ok = await storeManager.purchaseDarkroomPro()
                        if ok { dismiss() }
                    }
                } label: {
                    HStack {
                        if storeManager.isPurchasing {
                            ProgressView().tint(.white)
                        } else {
                            Text("一次永久买断  \(storeManager.product?.displayPrice ?? "¥68 早鸟 / ¥128 常规")")
                                .font(.system(size: 15, weight: .semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 50)
                    .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .disabled(storeManager.isPurchasing)

                HStack(spacing: 24) {
                    Button(l10n.tr("恢复购买")) {
                        Task {
                            await storeManager.restorePurchases()
                            if storeManager.isDarkroomUnlocked { dismiss() }
                        }
                    }
                    Button(l10n.tr("稍后再说")) { dismiss() }
                }
                .font(.system(size: 12.5))
                .foregroundStyle(PlataColors.dimEngraving)
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 22)
        }
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .presentationDetents([.medium, .large])
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(PlataColors.satinSilverLight)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(PlataColors.dimEngraving)
            }
        }
    }
}
