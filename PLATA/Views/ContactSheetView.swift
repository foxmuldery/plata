import SwiftUI
import UIKit

/// One cache per open sheet. Frame files are immutable and marks are separate overlays.
actor ContactSheetThumbnails {
    private let images = NSCache<NSString, UIImage>()

    init() {
        images.countLimit = 36
        images.totalCostLimit = 24 * 1024 * 1024
    }

    func image(for frame: SuperSnapFrame, in store: SuperSnapRollStore) -> UIImage? {
        let key = frame.thumbFileName as NSString
        if let cached = images.object(forKey: key) { return cached }
        guard !Task.isCancelled, let source = store.thumbnailImage(for: frame),
              let cg = source.cgImage else { return nil }
        // A missing proxy can fall back to the full negative. Never retain that in the grid.
        let image: UIImage?
        if max(cg.width, cg.height) > 512 {
            image = source.preparingThumbnail(of: CGSize(width: 512, height: 512))
        } else {
            image = source.preparingForDisplay() ?? source
        }
        guard !Task.isCancelled, let image, let pixels = image.cgImage else { return nil }
        images.setObject(image, forKey: key, cost: pixels.bytesPerRow * pixels.height)
        return image
    }

    func loupe(for frame: SuperSnapFrame, in store: SuperSnapRollStore, shortEdge: CGFloat) -> UIImage? {
        guard !Task.isCancelled, let source = store.fullImage(for: frame) else { return nil }
        // Only the fixed-size loupe uses this decoded preview. Double tap still
        // hands the unscaled original to the darkroom.
        let shortest = min(source.size.width, source.size.height)
        if shortest > shortEdge, shortEdge > 0 {
            let scale = shortEdge / shortest
            let target = CGSize(width: ceil(source.size.width * scale), height: ceil(source.size.height * scale))
            if let image = source.preparingThumbnail(of: target) { return image }
        }
        return source.preparingForDisplay() ?? source
    }

    func original(for frame: SuperSnapFrame, in store: SuperSnapRollStore) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        return store.fullImage(for: frame)
    }
}

private struct ContactSheetThumbnail: View {
    let frame: SuperSnapFrame
    let store: SuperSnapRollStore
    let cache: ContactSheetThumbnails
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 86)
                    .clipped()
                    .opacity(frame.mark == .reject ? 0.36 : 1.0)
            } else {
                Rectangle().fill(Color(white: 0.12)).frame(height: 86)
            }
        }
        .task(id: frame.id) {
            let loaded = await cache.image(for: frame, in: store)
            if !Task.isCancelled { image = loaded }
        }
        .onDisappear { image = nil }
    }
}

/// Elastic 15-second Crimson Safelight Developing Ritual + Archival 35mm Red-Chinagraph Contact Sheet.
/// - Shows a tactile 15s darkroom safelight developing animation (tap anywhere to fast-forward).
/// - Displays 35mm black-backed film strips with sprocket perforations, 1A..36A frame numbers,
///   micro-metadata (2.5m · 1/500 · ISO), tap to circle keeper (◯), button to strike reject (✕),
///   long-press for 8× circular optical loupe, double-tap (◎) to send straight to Standalone Darkroom,
///   and 1-tap 1,680px Red-Chinagraph Contact Sheet Poster export to Photos!
struct ContactSheetView: View {
    @ObservedObject var rollStore: SuperSnapRollStore
    @EnvironmentObject private var recipeStore: RecipeStore
    @ObservedObject private var l10n = PlataL10n.shared

    let rollId: UUID
    let runDevelopingRitual: Bool
    let onSendToDarkroom: (UIImage, FilmStock, OpticalColorFilter, SuperSnapFrame) -> Void
    let onDismiss: () -> Void

    @State private var developingRemaining: Int
    @State private var isDeveloping: Bool
    @State private var safelightBreath: Bool = false
    @Environment(\.displayScale) private var displayScale
    @GestureState private var loupeFrame: SuperSnapFrame?
    @State private var loupeImage: (id: UUID, image: UIImage)?
    @State private var openingFrame: SuperSnapFrame?
    @State private var feedbackFailure: FeedbackFailure?
    @State private var statusToast: String? = nil
    @State private var isExportingPoster: Bool = false
    @State private var thumbnails = ContactSheetThumbnails()

    private let chinagraphRed = Color(red: 217.0 / 255.0, green: 48.0 / 255.0, blue: 37.0 / 255.0)
    private let silverInk = Color(red: 224.0 / 255.0, green: 224.0 / 255.0, blue: 224.0 / 255.0)

    init(
        rollStore: SuperSnapRollStore,
        rollId: UUID,
        runDevelopingRitual: Bool,
        onSendToDarkroom: @escaping (UIImage, FilmStock, OpticalColorFilter, SuperSnapFrame) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.rollStore = rollStore
        self.rollId = rollId
        self.runDevelopingRitual = runDevelopingRitual
        self.onSendToDarkroom = onSendToDarkroom
        self.onDismiss = onDismiss
        _isDeveloping = State(initialValue: runDevelopingRitual)
        _developingRemaining = State(initialValue: runDevelopingRitual ? 15 : 0)
    }

    private var roll: SuperSnapRoll? {
        rollStore.roll(by: rollId)
    }

    var body: some View {
        ZStack {
            Color(red: 0.035, green: 0.035, blue: 0.042).ignoresSafeArea()

            if isDeveloping {
                developingRitualView
            } else if let roll {
                contactSheetContent(roll: roll)
            }

            if let frame = loupeFrame, let loupeImage, loupeImage.id == frame.id {
                opticalLoupeOverlay(frame: frame, image: loupeImage.image)
            }

            if let statusToast {
                Text(statusToast)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(SculptedKeyBackground(cornerRadius: 16))
                    .overlay(Capsule().stroke(chinagraphRed.opacity(0.75), lineWidth: 0.9))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 58)
                    .allowsHitTesting(false)
            }
        }
        .feedbackOnFailure($feedbackFailure)
        .task(id: loupeFrame?.id) {
            loupeImage = nil
            guard let frame = loupeFrame else { return }
            HapticEngine.shared.keyClick()
            let image = await thumbnails.loupe(for: frame, in: rollStore, shortEdge: ceil(268 * 1.85 * displayScale))
            guard !Task.isCancelled, loupeFrame?.id == frame.id else { return }
            if let image { loupeImage = (frame.id, image) }
            else { showToast(l10n.tr("底片读取失败或文件超限")) }
        }
        .task(id: openingFrame?.id) {
            guard let frame = openingFrame, let roll else { return }
            let original = await thumbnails.original(for: frame, in: rollStore)
            guard !Task.isCancelled, openingFrame?.id == frame.id else { return }
            openingFrame = nil
            openFrameInDarkroom(roll: roll, frame: frame, image: original)
        }
        .task(id: isDeveloping) {
            guard isDeveloping else { return }
            withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) {
                safelightBreath = true
            }
            while developingRemaining > 0 && isDeveloping && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard isDeveloping else { return }
                developingRemaining -= 1
            }
            if isDeveloping && !Task.isCancelled {
                finishDeveloping()
            }
        }
        .iosEdgeSwipeBack {
            openingFrame = nil
            onDismiss()
        }
        .onDisappear {
            AppReviewPrompter.shared.cancelPendingPrompt()
        }
    }

    // MARK: - 15s Crimson Darkroom Safelight Developing Ritual (Tap to Fast-Forward)

    private var developingRitualView: some View {
        VStack(spacing: 24) {
            Spacer()

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [chinagraphRed.opacity(safelightBreath ? 0.55 : 0.28), .clear],
                            center: .center,
                            startRadius: 10,
                            endRadius: 110
                        )
                    )
                    .frame(width: 220, height: 220)

                Circle()
                    .stroke(chinagraphRed.opacity(0.85), lineWidth: 1.6)
                    .frame(width: 112, height: 112)

                VStack(spacing: 4) {
                    Text(String(format: "%02d s", developingRemaining))
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("DEVELOPING")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(chinagraphRed)
                }
            }

            VStack(spacing: 6) {
                Text(l10n.tr("显影定影中 · 银盐接触印相表生成"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(silverInk)
                Text(l10n.tr("轻点屏幕可随时快进直达印相表"))
                    .font(.system(size: 11))
                    .foregroundStyle(PlataColors.dimEngraving)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture {
            finishDeveloping()
        }
    }

    private func finishDeveloping() {
        HapticEngine.shared.darkroomExposeComplete()
        SoundEngine.shared.playDarkroomComplete()
        withAnimation(.easeOut(duration: 0.25)) {
            isDeveloping = false
            developingRemaining = 0
        }
    }

    // MARK: - Archival 35mm Black-Backed Contact Sheet

    private func contactSheetContent(roll: SuperSnapRoll) -> some View {
        let keepers = roll.frames.filter { $0.mark == .keeper || $0.mark == .print }.count
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

        return VStack(spacing: 0) {
            // Top bar
            HStack {
                Button {
                    openingFrame = nil
                    HapticEngine.shared.keyClick()
                    onDismiss()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text(l10n.tr("返回"))
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(silverInk)
                    .frame(minWidth: 58, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)

                Spacer()

                VStack(spacing: 2) {
                    Text("CONTACT SHEET · 35MM")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .tracking(1.3)
                        .foregroundStyle(.white)
                    Text("\(roll.stockCode) · \(roll.frames.count) EXP · \(keepers) PICKS")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                }

                Spacer()

                Button {
                    exportPoster(roll: roll)
                } label: {
                    Text(isExportingPoster ? l10n.tr("导出中") : l10n.tr("导出印相表"))
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(SculptedKeyBackground(cornerRadius: 7, isCrimsonAccented: true))
                }
                .buttonStyle(MachinedButtonStyle())
                .disabled(isExportingPoster)
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)

            Text(l10n.tr("轻点画红圈 ◯ · 长按 8× 放大镜验焦 · 双击 ◎ 直入暗房精修"))
                .font(.system(size: 10))
                .foregroundStyle(PlataColors.dimEngraving)
                .padding(.bottom, 8)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    sprocketRailBar

                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(roll.frames) { frame in
                            contactFrameCell(roll: roll, frame: frame)
                        }
                    }
                    .padding(.horizontal, 12)

                    sprocketRailBar
                }
                .padding(.vertical, 8)
            }
        }
    }

    private var sprocketRailBar: some View {
        HStack(spacing: 8) {
            ForEach(0..<18, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.white.opacity(0.14))
                    .frame(height: 7)
            }
        }
        .padding(.horizontal, 12)
    }

    private func contactFrameCell(roll: SuperSnapRoll, frame: SuperSnapFrame) -> some View {
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("▸ \(frame.frameCode)")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(silverInk.opacity(0.80))
                Spacer()
                Button {
                    HapticEngine.shared.switchSnap()
                    let next: ChinagraphMark = (frame.mark == .reject) ? .none : .reject
                    setMark(next, on: frame)
                } label: {
                    Text("✕")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(frame.mark == .reject ? chinagraphRed : PlataColors.dimEngraving.opacity(0.70))
                        .frame(width: 22, height: 18)
                }
                .buttonStyle(.plain)
            }

            ZStack {
                ContactSheetThumbnail(frame: frame, store: rollStore, cache: thumbnails)

                // Red Chinagraph wax pencil overlay
                if frame.mark == .keeper {
                    Ellipse()
                        .stroke(chinagraphRed, lineWidth: 2.6)
                        .padding(4)
                } else if frame.mark == .print {
                    Ellipse()
                        .stroke(chinagraphRed, lineWidth: 2.6)
                        .padding(3)
                    Ellipse()
                        .stroke(chinagraphRed, lineWidth: 1.6)
                        .padding(8)
                } else if frame.mark == .reject {
                    Canvas { ctx, size in
                        var p = Path()
                        p.move(to: CGPoint(x: 10, y: 10)); p.addLine(to: CGPoint(x: size.width - 10, y: size.height - 10))
                        p.move(to: CGPoint(x: size.width - 10, y: 10)); p.addLine(to: CGPoint(x: 10, y: size.height - 10))
                        ctx.stroke(p, with: .color(chinagraphRed.opacity(0.85)), lineWidth: 2.2)
                    }
                }
            }
            .frame(height: 86)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
            )
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { openingFrame = frame }
            .onTapGesture(count: 1) {
                HapticEngine.shared.dialTick()
                let next: ChinagraphMark = (frame.mark == .keeper) ? .none : .keeper
                setMark(next, on: frame)
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.28, maximumDistance: 10)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .updating($loupeFrame) { value, state, _ in
                        if case .second(true, _) = value { state = frame }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(frame.frameCode) · \(frame.focusDistanceLabel) · \(frame.shutterLabel)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(frame.mark == .keeper || frame.mark == .print ? .isSelected : [])
            .accessibilityAction { setMark(frame.mark == .keeper ? .none : .keeper, on: frame) }
            .accessibilityAction(named: Text(l10n.t(.darkroomTitle))) { openingFrame = frame }

            Text("\(frame.focusDistanceLabel) · \(frame.shutterLabel)")
                .font(.system(size: 8.2, design: .monospaced))
                .foregroundStyle(frame.isBlurWarning ? Color(red: 0.96, green: 0.64, blue: 0.14) : PlataColors.dimEngraving)
                .lineLimit(1)
        }
        .padding(6)
        .background(Color(red: 0.07, green: 0.075, blue: 0.085), in: RoundedRectangle(cornerRadius: 6))
    }

    private func opticalLoupeOverlay(frame: SuperSnapFrame, image: UIImage) -> some View {
        ZStack {
            Color.black.opacity(0.75).ignoresSafeArea()
            VStack(spacing: 14) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 268, height: 268)
                    .scaleEffect(1.85)
                    .clipShape(Circle())
                    .overlay {
                        Circle()
                            .stroke(
                                LinearGradient(colors: [Color(white: 0.90), Color(white: 0.35), Color(white: 0.78)], startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 4.0
                            )
                    }
                    .shadow(color: .black.opacity(0.95), radius: 22)

                Text("8× OPTICAL LOUPE · \(frame.frameCode) · \(frame.focusDistanceLabel) · \(frame.shutterLabel) · ISO \(frame.iso)")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
            }
        }
        .allowsHitTesting(false)
    }

    private func openFrameInDarkroom(roll: SuperSnapRoll, frame: SuperSnapFrame, image: UIImage?) {
        guard let img = image else {
            showToast(l10n.tr("底片读取失败或文件超限"))
            return
        }
        setMark(.print, on: frame)
        HapticEngine.shared.filmLoadConfirm()
        SoundEngine.shared.playFilmLoad()
        let stock = recipeStore.stocks.first(where: { $0.id == roll.stockId }) ?? recipeStore.selectedStock
        let filter = OpticalColorFilter(rawValue: roll.filterRawValue) ?? .off
        onSendToDarkroom(img, stock, filter, frame)
    }

    private func setMark(_ mark: ChinagraphMark, on frame: SuperSnapFrame) {
        if !rollStore.updateMark(rollId: rollId, frameId: frame.id, mark: mark) {
            showToast(l10n.tr("底片保存失败，请重试"))
        }
    }

    private func exportPoster(roll: SuperSnapRoll) {
        guard !isExportingPoster else { return }
        isExportingPoster = true
        HapticEngine.shared.darkroomExposeStart()
        Task { @MainActor in
            defer { isExportingPoster = false }
            do {
                let meta = PrintExportMetadata(stockCode: roll.stockCode, filterCode: roll.filterRawValue,
                                               toningCode: "SILVER", preset: .archiveFull)
                let store = rollStore
                try await store.sheetExport.export(roll) { page in
                    let poster = await Task.detached(priority: .userInitiated) {
                        autoreleasepool {
                            ContactSheetPosterRenderer.completePage(page) { store.thumbnailImage(for: $0) }
                        }
                    }.value
                    guard let poster else { throw ContactSheetExport.Failure.missingImage }
                    try Task.checkCancellation()
                    try await MonochromeEngine.shared.saveToPhotoLibrary(poster, metadata: meta)
                }
                HapticEngine.shared.darkroomExposeComplete()
                SoundEngine.shared.playDarkroomComplete()
                showToast(l10n.tr("1680px 红蜡笔接触印相表已存相册"))
                AppReviewPrompter.shared.recordPrintExportedAndMaybePrompt(
                    dedupToken: "contact-sheet-\(roll.id.uuidString)"
                ) {
                    isExportingPoster || isDeveloping || loupeFrame != nil || openingFrame != nil
                }
            } catch ContactSheetExport.Failure.missingImage {
                feedbackFailure = FeedbackFailure(.contactSheet, l10n.tr("底片读取失败或文件超限"))
            } catch MonochromeEngine.PhotoWriteFailure.accessDenied {
                feedbackFailure = FeedbackFailure(.contactSheet, l10n.tr("导出失败：请开启相册写入权限"))
            } catch {
                feedbackFailure = FeedbackFailure(.contactSheet, l10n.tr("导出失败，请重试"))
            }
        }
    }

    private func showToast(_ text: String) {
        statusToast = text
        Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            await MainActor.run {
                if statusToast == text { statusToast = nil }
            }
        }
    }
}
