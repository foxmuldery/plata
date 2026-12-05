import SwiftUI

/// Clean, honest, zero-subscription one-time Darkroom unlock sheet.
struct DarkroomPaywallSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var storeManager: StoreManager

    var body: some View {
        VStack(spacing: 20) {
            Capsule()
                .fill(PlataColors.satinSilverDark)
                .frame(width: 36, height: 4)
                .padding(.top, 10)

            VStack(spacing: 6) {
                Text("PLATA · 银室独立暗房")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel)
                Text("相机快拍永久免费 · 暗房一次买断，绝无订阅")
                    .font(.system(size: 13))
                    .foregroundStyle(PlataColors.satinSilverLight)
            }

            VStack(alignment: .leading, spacing: 12) {
                featureRow(icon: "dial.medium", title: "精确暗房冲印", detail: "高光 / 低光 / 多反差相纸 / 有机银盐颗粒无限精调与导出")
                featureRow(icon: "tray.and.arrow.down", title: "保存个人默认配方", detail: "把暗房里调好的专属黑白配方存回主相机滚轮，出门一键快拍")
                featureRow(icon: "photo.artframe", title: "相纸调色与装裱", detail: "纯银 / 硒调 / 暖调银盐相纸，支持导入相册旧照重冲")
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
                        Text("一次买断永久解锁  \(storeManager.product?.displayPrice ?? "¥48 / $9.99")")
                            .font(.system(size: 15, weight: .semibold))
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .disabled(storeManager.isPurchasing)

            HStack(spacing: 24) {
                Button("恢复购买") {
                    Task {
                        await storeManager.restorePurchases()
                        if storeManager.isDarkroomUnlocked { dismiss() }
                    }
                }
                Button("稍后再说") { dismiss() }
            }
            .font(.system(size: 12))
            .foregroundStyle(PlataColors.dimEngraving)

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 22)
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .presentationDetents([.medium])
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
