import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UIKit

/// Darkroom Recipe Save & Offline Share Sheet.
/// Lets the photographer:
/// 1) Save the current darkroom look back into the Camera film drawer as a reusable stock,
/// 2) Preview & export the high-craft 3:4 Archival Darkroom Recipe Card (H&D curve + offline QR),
/// 3) Copy the compact `PLATA-R1:...` short code for Xiaohongshu / WeChat / IG captions (0 server cost).
struct RecipeShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var l10n = PlataL10n.shared

    let baseStock: FilmStock
    let activeFilter: OpticalColorFilter
    let params: DarkroomRecipeParams
    let previewPrint: UIImage?
    let onRecipeSaved: (FilmStock) -> Void
    var onRequirePro: ((Ag47PaywallContext) -> Void)? = nil

    @State private var recipeName: String
    @State private var renderedCard: UIImage?
    @State private var hasStartedPreviewRender = false
    @State private var feedbackFailure: FeedbackFailure?
    @State private var toastMessage: String?
    @State private var toastTask: Task<Void, Never>? = nil
    @State private var shareFailure: FeedbackFailure?
    @State private var shareItem: ShareableImage?
    @State private var writingCard: (token: UInt64, signature: String, image: UIImage)?
    @State private var renderingExport: (token: UInt64, signature: String)? = nil
    @State private var exportSequence: UInt64 = 0
    @State private var exportTask: (token: UInt64, task: Task<Void, Never>)? = nil
    @State private var cardExportCache = PrintExportIdempotencyCache<UIImage>()

    init(
        baseStock: FilmStock,
        activeFilter: OpticalColorFilter,
        params: DarkroomRecipeParams,
        previewPrint: UIImage?,
        onRecipeSaved: @escaping (FilmStock) -> Void,
        onRequirePro: ((Ag47PaywallContext) -> Void)? = nil
    ) {
        self.baseStock = baseStock
        self.activeFilter = activeFilter
        self.params = params
        self.previewPrint = previewPrint
        self.onRecipeSaved = onRecipeSaved
        self.onRequirePro = onRequirePro
        _recipeName = State(initialValue: "\(baseStock.code) LAB")
    }

    private var currentPayload: PlataRecipePayload {
        PlataRecipePayload(
            name: recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(baseStock.code) LAB" : recipeName,
            baseStockId: baseStock.isCustom ? PlataRecipePayload.inferBaseStockId(from: params) : baseStock.id,
            filter: activeFilter,
            params: params
        )
    }

    private var currentCardSignature: String {
        let code = RecipeShareCodec.encodeR2BatchCode(currentPayload)
        let title = currentPayload.displayTitle
        let previewIdentity = previewPrint.map { "\(ObjectIdentifier($0))_\(Int($0.size.width))x\(Int($0.size.height))" } ?? "none"
        return "\(code)|\(title)|\(previewIdentity)"
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    // Name input in CNC recessed aluminum trough
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.tr("RECIPE TITLE · 配方名称"))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .tracking(1.2)
                            .foregroundStyle(PlataColors.dimEngraving)

                        TextField(l10n.tr("配方名称"), text: $recipeName)
                            .font(.system(size: 15, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PlataColors.engravedLabel)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .cncRecessedWell(cornerRadius: 10)
                    }

                    // Live rendered archival recipe card preview
                    if let card = renderedCard {
                        Image(uiImage: card)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 340)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.white.opacity(0.16), lineWidth: 1.0)
                            )
                            .shadow(color: .black.opacity(0.6), radius: 12, y: 6)
                            .accessibilityLabel("暗房配方卡预览，含 H&D 特性曲线与 Ag47-R2 光学配方条")
                    }

                    // Primary action: Save to Darkroom Toning Card Box (strictly decoupled from Camera film rolls)
                    Button {
                        guard storeManager.canSaveCustomRecipe else {
                            dismiss()
                            onRequirePro?(.customRecipe)
                            return
                        }
                        var savedParams = params
                        savedParams.defaultFilter = activeFilter
                        let created = recipeStore.saveCustomRecipe(
                            name: recipeName,
                            basedOn: baseStock,
                            params: savedParams
                        )
                        HapticEngine.shared.filmLoadConfirm()
                        SoundEngine.shared.playFilmLoad()
                        dismiss()
                        onRecipeSaved(created)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.stack.badge.plus")
                            Text(l10n.tr("存入暗房调色卡"))
                                .font(.system(size: 14.5, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 48)
                        .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(MachinedButtonStyle())

                    // Offline Viral Sharing Row: Save Recipe Card PNG + Copy Ag47-R2 Batch Cipher
                    HStack(spacing: 10) {
                        Button {
                            exportCard(sharing: false)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "film")
                                Text(l10n.tr("保存配方卡"))
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PlataColors.engravedLabel)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .background(SculptedKeyBackground(cornerRadius: 10))
                        }
                        .buttonStyle(MachinedButtonStyle())
                        .disabled(writingCard != nil || renderingExport != nil)

                        Button {
                            let code = RecipeShareCodec.encodeR2BatchCode(currentPayload)
                            UIPasteboard.general.string = code
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            showToast(l10n.tr("已复制离线配方口令（可贴入小红书正文）"))
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.on.doc")
                                Text(l10n.tr("复制口令"))
                            }
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(PlataColors.engravedLabel)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .background(SculptedKeyBackground(cornerRadius: 10))
                        }
                        .buttonStyle(MachinedButtonStyle())
                    }

                    // Native system share sheet for direct AirDrop / WeChat / Xiaohongshu card sharing
                    Button {
                        HapticEngine.shared.keyClick()
                        exportCard(sharing: true)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "square.and.arrow.up")
                            Text(l10n.tr("分享高清暗房配方卡（1440×1920）"))
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .cncRecessedWell(cornerRadius: 10)
                    }
                    .buttonStyle(.plain)
                    .disabled(
                        renderingExport != nil
                            || (writingCard != nil && writingCard?.signature != currentCardSignature)
                    )

                    if let toastMessage {
                        Text(toastMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                            .multilineTextAlignment(.center)
                            .padding(.top, 2)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(PlataColors.anodizedChassis.ignoresSafeArea())
            .navigationTitle(l10n.tr("暗房配方与分享"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.tr("完成")) { dismiss() }
                        .foregroundStyle(PlataColors.satinSilverLight)
                }
            }
            .task(id: currentCardSignature) {
                let signature = currentCardSignature
                let mismatchRendering = renderingExport.map { $0.signature != signature } ?? false
                let mismatchWriting = writingCard.map { $0.signature != signature } ?? false
                if mismatchRendering || mismatchWriting {
                    exportTask?.task.cancel()
                    exportTask = nil
                    if mismatchRendering { renderingExport = nil }
                }
                toastTask?.cancel()
                toastMessage = nil
                await rebuildCardPreview(for: signature)
            }
            .onDisappear {
                toastTask?.cancel()
                toastTask = nil
                exportTask?.task.cancel()
                exportTask = nil
                renderingExport = nil
            }
            .sheet(item: $shareItem, onDismiss: {
                if let issue = shareFailure {
                    feedbackFailure = issue
                    shareFailure = nil
                }
            }) { item in
                ActivityShareController(items: [item.image])
                    .ignoresSafeArea()
            }
        }
        .feedbackOnFailure($feedbackFailure)
        .preferredColorScheme(.dark)
    }

    private func rebuildCardPreview(for signature: String) async {
        let payload = currentPayload
        let thumb = previewPrint
        let shouldDebounce = hasStartedPreviewRender
        hasStartedPreviewRender = true
        if shouldDebounce {
            do {
                // Coalesce rapid title edits while keeping the initial preview immediate.
                try await Task.sleep(nanoseconds: 140_000_000)
            } catch {
                return
            }
        }
        guard !Task.isCancelled else { return }

        let card = await Task.detached(priority: .userInitiated) {
            DarkroomRecipeCardRenderer.renderCard(
                payload: payload,
                previewPrint: thumb,
                cardWidth: 720,
                cardHeight: 960
            )
        }.value

        // Detached rendering cannot be stopped mid-draw; never let a stale task replace the
        // preview for a newer title or recipe snapshot.
        guard !Task.isCancelled, currentCardSignature == signature else { return }
        renderedCard = card
    }

    private func exportCard(sharing: Bool) {
        guard storeManager.canExportRecipeCard else {
            dismiss()
            onRequirePro?(.recipeCard)
            return
        }
        let sig = currentCardSignature
        if let pending = writingCard {
            if sharing && pending.signature == sig { shareItem = ShareableImage(image: pending.image) }
            return
        }
        if sharing, let cached = cardExportCache.reusableForShare(signature: sig) {
            shareItem = ShareableImage(image: cached)
            return
        }
        guard renderingExport == nil else { return }

        let payload = currentPayload
        let thumb = previewPrint
        let meta = PrintExportMetadata(stockCode: payload.displayTitle, filterCode: activeFilter.rawValue,
                                       toningCode: params.toning.rawValue, preset: .social1440)
        exportSequence &+= 1
        let token = exportSequence
        renderingExport = (token, sig)
        exportTask?.task.cancel()
        exportTask = (token, Task { @MainActor in
            defer {
                if renderingExport?.token == token {
                    renderingExport = nil
                }
                if exportTask?.token == token {
                    exportTask = nil
                }
                if writingCard?.token == token { writingCard = nil }
            }

            let card = await Task.detached(priority: .userInitiated) {
                DarkroomRecipeCardRenderer.renderCard(payload: payload, previewPrint: thumb)
            }.value
            guard !Task.isCancelled, renderingExport?.token == token, currentCardSignature == sig else { return }

            renderingExport = nil
            writingCard = (token, sig, card)
            if sharing { shareItem = ShareableImage(image: card) }
            do {
                try await MonochromeEngine.shared.saveToPhotoLibrary(card, metadata: meta)
                cardExportCache.recordExport(signature: sig, artifact: card, savedToGallery: true)
                guard !Task.isCancelled else { return }
                if !sharing {
                    HapticEngine.shared.darkroomExposeComplete()
                    SoundEngine.shared.playDarkroomComplete()
                }
                showToast(sharing ? l10n.tr("成片已同步保存至相册") : l10n.tr("暗房配方卡已保存至相册（可配成片发双图流）"))
            } catch {
                if error is CancellationError || Task.isCancelled { return }
                LaunchDiagnosticsLogger.shared.log(category: "RecipeShare", level: .warning, "Card save failed: \(error.localizedDescription)")
                let issue = FeedbackFailure(.recipeCard, error is MonochromeEngine.PhotoWriteFailure
                    ? l10n.tr("导出失败：请开启相册写入权限") : l10n.tr("配方卡保存失败，请重试"))
                if shareItem != nil { shareFailure = issue } else { feedbackFailure = issue }
            }
        })
    }

    private func showToast(_ msg: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toastMessage = msg
        }
        toastTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(2600)) } catch { return }
            withAnimation(.easeOut(duration: 0.2)) {
                toastMessage = nil
            }
            toastTask = nil
        }
    }
}

/// Zero-Server Offline Recipe Import Sheet (opened from Film Catalog or `plata://recipe?d=...`).
/// Supports:
/// 1) Importing a QR PNG / Xiaohongshu recipe card screenshot directly from Photos (solves single-phone scanning),
/// 2) Pasting `PLATA-R1:...` or `plata://recipe?d=...` (even embedded inside a full social post caption),
/// 3) Inspecting a transparent parameter + H&D curve breakdown card BEFORE saving into user custom stocks.
struct RecipeImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var recipeStore: RecipeStore
    @ObservedObject private var l10n = PlataL10n.shared

    let initialPayload: PlataRecipePayload?
    var appliesImmediately: Bool = true
    let onImported: (FilmStock) -> Void

    @State private var codeInput: String = ""
    @State private var decodedPayload: PlataRecipePayload?
    @State private var errorMessage: String?
    @State private var qrPickerItem: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    // Header note
                    HStack(spacing: 10) {
                        CrimsonPilotDot(size: 7)
                        Text(l10n.tr("离线导入 · 支持识别光学条配方卡、旧版 QR 卡或粘贴口令"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PlataColors.satinSilverLight)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .cncRecessedWell(cornerRadius: 9)

                    // Method 1: Import QR PNG directly from Photos library (solves single-phone Xiaohongshu screenshot!)
                    let scanCardTitle = l10n.tr("从相册识码导入配方卡 / 截图")
                    let scanCardSub = l10n.tr("离线导入 · 支持识别光学条配方卡、旧版 QR 卡或粘贴口令")
                    PhotosPicker(selection: $qrPickerItem, matching: .images) {
                        HStack(spacing: 10) {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 18, weight: .semibold))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(scanCardTitle)
                                    .font(.system(size: 14, weight: .semibold))
                                Text(scanCardSub)
                                    .font(.system(size: 11))
                                    .foregroundStyle(PlataColors.dimEngraving)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PlataColors.dimEngraving)
                        }
                        .foregroundStyle(PlataColors.engravedLabel)
                        .padding(14)
                        .background(SculptedKeyBackground(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)

                    // Method 2: Paste PLATA-R1 short code or social caption
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(l10n.tr("RECIPE CODE · 配方口令 / 链接"))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .tracking(1.0)
                                .foregroundStyle(PlataColors.dimEngraving)
                            Spacer()
                            Button {
                                if let clip = UIPasteboard.general.string {
                                    codeInput = clip
                                    parseTextInput(clip)
                                } else {
                                    errorMessage = l10n.tr("剪贴板为空")
                                }
                            } label: {
                                Label(l10n.tr("粘贴剪贴板"), systemImage: "doc.on.clipboard")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                            }
                            .buttonStyle(.plain)
                        }

                        TextField(l10n.tr("粘贴 Ag47 配方口令或完整配文"), text: $codeInput, axis: .vertical)
                            .lineLimit(2...4)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(PlataColors.engravedLabel)
                            .padding(12)
                            .cncRecessedWell(cornerRadius: 10)
                            .onChange(of: codeInput) { _, next in
                                if next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    decodedPayload = nil
                                    errorMessage = nil
                                } else {
                                    parseTextInput(next)
                                }
                            }
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(PlataColors.crimsonReadout)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    // Transparent Parameter Breakdown Preview Card before saving!
                    if let payload = decodedPayload {
                        transparentBreakdownCard(payload)

                        Button {
                            let imported = recipeStore.importSharedRecipe(payload)
                            HapticEngine.shared.filmLoadConfirm()
                            SoundEngine.shared.playFilmLoad()
                            LaunchDiagnosticsLogger.shared.log(category: "Recipe", "Imported shared recipe: \(imported.code) (base=\(payload.b))")
                            onImported(imported)
                            dismiss()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                Text(l10n.tr(appliesImmediately ? "装入自定义胶卷槽并立即启用" : "存入暗房调色卡"))
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 50)
                            .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(MachinedButtonStyle())
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
            .background(PlataColors.anodizedChassis.ignoresSafeArea())
            .navigationTitle(l10n.tr("导入胶片配方"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.tr("关闭")) { dismiss() }
                        .foregroundStyle(PlataColors.satinSilverLight)
                }
            }
            .onAppear {
                if let initialPayload {
                    decodedPayload = initialPayload
                    codeInput = RecipeShareCodec.encodeR2BatchCode(initialPayload)
                }
            }
            .onChange(of: qrPickerItem) { _, item in
                guard let item else { return }
                Task {
                    let result: Result<PlataRecipePayload, Error> = await Task.detached(priority: .userInitiated) {
                        do {
                            guard let data = try await item.loadTransferable(type: Data.self) else {
                                return .failure(RecipeShareCodec.CodecError.qrNotFoundInImage)
                            }
                            try Task.checkCancellation()
                            // Enforce 50 MB file cap & bounded 2048px ImageIO thumbnail decode off MainActor
                            guard !data.isEmpty, data.count <= 50 * 1024 * 1024 else {
                                return .failure(RecipeShareCodec.CodecError.qrNotFoundInImage)
                            }
                            let downsampled: UIImage? = autoreleasepool {
                                guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
                                let opts: [CFString: Any] = [
                                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceShouldCacheImmediately: true,
                                    kCGImageSourceThumbnailMaxPixelSize: 2048
                                ]
                                guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                                    return nil
                                }
                                return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
                            }
                            try Task.checkCancellation()
                            guard let img = downsampled else {
                                return .failure(RecipeShareCodec.CodecError.qrNotFoundInImage)
                            }
                            let payload = try RecipeShareCodec.decodeFromImage(img)
                            return .success(payload)
                        } catch {
                            return .failure(error)
                        }
                    }.value
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        switch result {
                        case .success(let payload):
                            decodedPayload = payload
                            codeInput = RecipeShareCodec.encodeR2BatchCode(payload)
                            errorMessage = nil
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                        case .failure(let error):
                            decodedPayload = nil
                            errorMessage = error.localizedDescription
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func parseTextInput(_ text: String) {
        do {
            let payload = try RecipeShareCodec.decode(from: text)
            decodedPayload = payload
            errorMessage = nil
            HapticEngine.shared.keyClick()
        } catch {
            decodedPayload = nil
            errorMessage = error.localizedDescription
        }
    }

    private func transparentBreakdownCard(_ payload: PlataRecipePayload) -> some View {
        let base = payload.resolvedBaseStock
        let params = payload.toDarkroomParams()
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(payload.displayTitle)
                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                    Text("\(base.code) · \(base.displayName) · ISO \(base.iso)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(PlataColors.satinSilverMid)
                }
                Spacer()
                Text(l10n.tr("参数透明拆解"))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.08), in: Capsule())
            }

            // Live SwiftUI H&D Curve preview
            MiniHDCurveView(params: params)
                .frame(height: 92)
                .cncRecessedWell(cornerRadius: 8)

            // 4-tile Optical & Chemistry breakdown
            HStack(spacing: 8) {
                breakdownPill(title: l10n.tr("滤镜"), value: payload.resolvedFilter.rawValue)
                breakdownPill(title: l10n.tr("显影"), value: payload.resolvedChemistry.shortZh)
                breakdownPill(title: l10n.tr("相纸"), value: payload.resolvedToning.localizedTitle)
                breakdownPill(title: l10n.tr("装裱"), value: payload.resolvedMatStyle.shortZh)
            }

            // 4-parameter vernier summary
            HStack(spacing: 8) {
                breakdownPill(title: l10n.tr("高光"), value: String(format: "%+.1f", payload.h))
                breakdownPill(title: l10n.tr("低光"), value: String(format: "%+.1f", payload.s))
                breakdownPill(title: l10n.tr("反差"), value: String(format: "%+.1f", payload.g))
                breakdownPill(title: l10n.tr("颗粒"), value: String(format: "%+.1f", payload.r))
            }
        }
        .padding(14)
        .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.45), lineWidth: 1.0)
        )
    }

    private func breakdownPill(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(PlataColors.dimEngraving)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(PlataColors.engravedLabel)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

private struct MiniHDCurveView: View {
    let params: DarkroomRecipeParams

    var body: some View {
        Canvas { ctx, size in
            let inset: CGFloat = 10
            let plot = CGRect(x: inset, y: inset, width: size.width - inset * 2, height: size.height - inset * 2)

            // Reference linear curve
            var refPath = Path()
            let refParams = DarkroomRecipeParams.neutralDigitalReference
            let steps = 40
            for i in 0...steps {
                let t = Float(i) / Float(steps)
                let ev = -4.0 + t * 8.0
                let yVal = SensitometryMath.evalHDCurve(linearExposure: 0.18 * pow(2.0, ev), params: refParams)
                let pt = CGPoint(x: plot.minX + CGFloat(t) * plot.width, y: plot.maxY - CGFloat(yVal) * plot.height)
                if i == 0 { refPath.move(to: pt) } else { refPath.addLine(to: pt) }
            }
            ctx.stroke(refPath, with: .color(.white.opacity(0.22)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 4]))

            // Active curve
            var activePath = Path()
            for i in 0...steps {
                let t = Float(i) / Float(steps)
                let ev = -4.0 + t * 8.0
                let yVal = SensitometryMath.evalHDCurve(linearExposure: 0.18 * pow(2.0, ev), params: params)
                let pt = CGPoint(x: plot.minX + CGFloat(t) * plot.width, y: plot.maxY - CGFloat(yVal) * plot.height)
                if i == 0 { activePath.move(to: pt) } else { activePath.addLine(to: pt) }
            }
            ctx.stroke(
                activePath,
                with: .color(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0)),
                style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
            )
        }
    }
}

private struct ShareableImage: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct ActivityShareController: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
