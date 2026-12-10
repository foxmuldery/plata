import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Design Tokens (German Optical Instrument × Museum Baryta Gallery)

enum Ag47WidgetPalette {
    static let barytaPaper      = Color(red: 0.957, green: 0.953, blue: 0.933) // #F4F3EE warm archival baryta
    static let barytaInkPrimary = Color(red: 0.110, green: 0.118, blue: 0.133) // #1C1E22
    static let barytaInkMuted   = Color(red: 0.369, green: 0.380, blue: 0.400) // #5E6166
    static let obsidianMid      = Color(red: 0.078, green: 0.082, blue: 0.094) // #141518
    static let satinTitanium    = Color(red: 0.918, green: 0.929, blue: 0.949) // #EAEDF2
    static let titaniumMuted    = Color(red: 0.549, green: 0.573, blue: 0.616) // #8C929D
    static let pilotCrimson     = Color(red: 0.784, green: 0.137, blue: 0.173) // #C8232C
    static let safelightRed     = Color(red: 0.851, green: 0.220, blue: 0.259) // #D93842
    static let safelightBg      = Color(red: 0.031, green: 0.016, blue: 0.020) // #080405
    static let filmAmber        = Color(red: 0.850, green: 0.730, blue: 0.450)
}

// MARK: - Timeline Entry & Provider

struct Ag47GalleryEntry: TimelineEntry {
    let date: Date
    let snapshot: Ag47EcosystemSnapshot
    let manifest: Ag47GalleryManifest
    let interactiveState: Ag47WidgetInteractiveState
    let config: Ag47GalleryWidgetConfigIntent

    var effectiveMount: Ag47WidgetMountStyle {
        let requested = config.mountStyle.mountStyle
        if requested.requiresAg47Plus && !snapshot.hasAg47Plus {
            return .galleryWhite
        }
        return requested
    }

    var effectiveHideMark: Bool {
        config.hideBrandMark && snapshot.hasAg47Plus
    }

    var visibleItems: [Ag47GalleryPrintItem] {
        Array(manifest.items.prefix(6))
    }

    var activeIndex: Int {
        guard !visibleItems.isEmpty else { return 0 }
        return ((interactiveState.currentPhotoIndex % visibleItems.count) + visibleItems.count) % visibleItems.count
    }

    var activeItem: Ag47GalleryPrintItem? {
        guard visibleItems.indices.contains(activeIndex) else { return nil }
        return visibleItems[activeIndex]
    }

    var langRaw: String { snapshot.appLanguageRaw }
}

struct Ag47GalleryTimelineProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> Ag47GalleryEntry {
        makeEntry(date: Date(), config: Ag47GalleryWidgetConfigIntent())
    }

    func snapshot(for configuration: Ag47GalleryWidgetConfigIntent, in context: Context) async -> Ag47GalleryEntry {
        makeEntry(date: Date(), config: configuration)
    }

    func timeline(for configuration: Ag47GalleryWidgetConfigIntent, in context: Context) async -> Timeline<Ag47GalleryEntry> {
        let now = Date()
        let entry = makeEntry(date: now, config: configuration)
        let next = Calendar.current.date(byAdding: .hour, value: 6, to: now) ?? now.addingTimeInterval(21600)
        return Timeline(entries: [entry], policy: .after(next))
    }

    private func makeEntry(date: Date, config: Ag47GalleryWidgetConfigIntent) -> Ag47GalleryEntry {
        let snapshot = Ag47SharedStore.loadSnapshot()
        let manifest = Ag47SharedStore.loadGalleryManifest()
        let state = Ag47SharedStore.loadWidgetState()
        return Ag47GalleryEntry(
            date: date,
            snapshot: snapshot,
            manifest: manifest,
            interactiveState: state,
            config: config
        )
    }
}

// MARK: - Thumbnail Disk Loader (Pre-baked <= 600px Upright Grayscale JPEG -> < 1.2 MB RAM)

enum Ag47WidgetThumbLoader {
    static func loadImage(for item: Ag47GalleryPrintItem?) -> UIImage? {
        guard let item else { return nil }
        let url = Ag47AppGroup.thumbsDirectoryURL().appendingPathComponent(item.thumbFilename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

// MARK: - Pure Museum Gallery Print Frame Widget View (01 Small / 02 Medium / 05 135 Sprocket & 7 Mounts / 06 StandBy Safelight)

struct Ag47GalleryFrameWidgetView: View {
    let entry: Ag47GalleryEntry
    var previewFamily: WidgetFamily? = nil
    var previewShowsBackground: Bool? = nil
    var previewAccentedGlass: Bool = false
    var previewThumbOverride: UIImage? = nil
    var previewApplyContainerBackground: Bool = false

    @Environment(\.widgetFamily) private var envFamily
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var envShowsBackground

    private var family: WidgetFamily { previewFamily ?? envFamily }
    private var showsBackground: Bool { previewShowsBackground ?? envShowsBackground }
    private var isFullColor: Bool { !previewAccentedGlass && renderingMode == .fullColor }

    private var isDarkMount: Bool {
        switch entry.effectiveMount {
        case .darkroomBlack, .fullBleed, .perforated135:
            return true
        case .galleryWhite, .handFiled, .doubleRule, .instantPlate:
            return false
        }
    }

    private var rootDeepLink: URL {
        Ag47DeepLink.printRoom(negativeId: entry.activeItem?.id).url
    }

    var body: some View {
        Group {
            if !showsBackground {
                standBySafelightView
            } else {
                frontPrintView
            }
        }
        // iOS 26 safeguard: always attach widgetURL at root rather than wrapping accented Images inside Link.
        .widgetURL(rootDeepLink)
        .background {
            if previewApplyContainerBackground {
                widgetBackground
            }
        }
        .containerBackground(for: .widget) {
            widgetBackground
        }
    }

    // MARK: - Background Surface (4-Mode Safe: Default / Dark / Tinted / iOS 26 Liquid Glass Clear)

    @ViewBuilder
    private var widgetBackground: some View {
        if !showsBackground {
            Ag47WidgetPalette.safelightBg
        } else if !isFullColor {
            Color.clear
        } else if isDarkMount {
            Ag47WidgetPalette.obsidianMid
        } else {
            Ag47WidgetPalette.barytaPaper
        }
    }

    // MARK: - Exhibition Print Layouts

    @ViewBuilder
    private var frontPrintView: some View {
        let thumb = previewThumbOverride ?? Ag47WidgetThumbLoader.loadImage(for: entry.activeItem)
        switch family {
        case .systemSmall:
            smallPrintLayout(thumb: thumb)
        case .systemMedium:
            mediumPrintLayout(thumb: thumb)
        default:
            largePrintLayout(thumb: thumb)
        }
    }

    private func smallPrintLayout(thumb: UIImage?) -> some View {
        let mount = entry.effectiveMount
        return GeometryReader { geo in
            if mount == .fullBleed {
                ZStack(alignment: .bottomLeading) {
                    framedPhoto(thumb: thumb, mount: mount, cornerRadius: 0)
                        .frame(width: geo.size.width, height: geo.size.height)
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.55)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    HStack {
                        Text(entry.activeItem?.stockCode ?? entry.snapshot.activeStockCode)
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.9))
                        Spacer(minLength: 4)
                        if !entry.effectiveHideMark {
                            brandPlaque(isDark: true)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            } else {
                let sidePad: CGFloat = mount == .instantPlate ? 11 : 12
                let topPad: CGFloat = 11
                let bottomPad: CGFloat = mount == .instantPlate ? 12 : 10
                let photoCorner: CGFloat = (mount == .handFiled || mount == .doubleRule || mount == .perforated135) ? 3 : 11
                VStack(spacing: 7) {
                    framedPhoto(thumb: thumb, mount: mount, cornerRadius: photoCorner)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    HStack(alignment: .center, spacing: 4) {
                        Text(smallCaptionText)
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .tracking(0.3)
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 3)
                        if !entry.effectiveHideMark {
                            brandPlaque(isDark: isDarkMount)
                        }
                    }
                    .padding(.horizontal, 1)
                }
                .padding(.top, topPad)
                .padding(.horizontal, sidePad)
                .padding(.bottom, bottomPad)
            }
        }
    }

    private func mediumPrintLayout(thumb: UIImage?) -> some View {
        let mount = entry.effectiveMount
        let pad: CGFloat = mount == .fullBleed ? 0 : 12
        let photoCorner: CGFloat = (mount == .fullBleed) ? 0 : ((mount == .handFiled || mount == .doubleRule || mount == .perforated135) ? 3 : 11)
        return HStack(spacing: mount == .fullBleed ? 0 : 14) {
            framedPhoto(thumb: thumb, mount: mount, cornerRadius: photoCorner)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1.38)

            if mount != .fullBleed {
                VStack(alignment: .leading, spacing: 0) {
                    // Calm Museum Archive Index Header
                    HStack(spacing: 4.5) {
                        Circle()
                            .fill(Ag47WidgetPalette.pilotCrimson)
                            .frame(width: 5, height: 5)
                            .widgetAccentable(true)
                        Text(archiveCounterLabel)
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(inkSecondary)
                            .monospacedDigit()
                    }

                    Text(entry.activeItem?.stockCode ?? entry.snapshot.activeStockCode)
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(inkPrimary)
                        .lineLimit(1)
                        .padding(.top, 6)

                    Text(mediumSpecSubtitle)
                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                        .lineSpacing(2)
                        .foregroundStyle(inkSecondary)
                        .lineLimit(2)
                        .padding(.top, 3)

                    // 5-Step Silver-Gelatin Tonal Swatch Strip
                    tonalSwatchStrip(steps: 5, toning: entry.activeItem?.toningCode ?? "SILVER")
                        .frame(height: 5)
                        .padding(.top, 9)

                    Spacer(minLength: 8)

                    // Pure ‹ / › Exhibition Print Stepper (zero extra button clutter)
                    if entry.visibleItems.count > 1 {
                        printStepperBar(compact: true)
                    }

                    HStack {
                        Text(Ag47WidgetL10n.tr("mount.\(mount.rawValue)", langRaw: entry.langRaw))
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(inkSecondary.opacity(0.85))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if !entry.effectiveHideMark {
                            brandPlaque(isDark: isDarkMount)
                        }
                    }
                    .padding(.top, 7)
                }
                .frame(width: 116)
                .padding(.vertical, 2)
            }
        }
        .padding(pad)
    }

    private func largePrintLayout(thumb: UIImage?) -> some View {
        let mount = entry.effectiveMount
        let sidePad: CGFloat = mount == .fullBleed ? 0 : 18
        let topPad: CGFloat = mount == .fullBleed ? 0 : 18
        let bottomPad: CGFloat = mount == .fullBleed ? 0 : 16
        let photoCorner: CGFloat = (mount == .fullBleed) ? 0 : ((mount == .handFiled || mount == .doubleRule || mount == .perforated135) ? 3 : 11)
        return VStack(spacing: 12) {
            framedPhoto(thumb: thumb, mount: mount, cornerRadius: photoCorner)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if mount != .fullBleed {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(Ag47WidgetPalette.pilotCrimson)
                                .frame(width: 5, height: 5)
                                .widgetAccentable(true)
                            Text(entry.activeItem?.stockCode ?? entry.snapshot.activeStockCode)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(inkPrimary)
                            Text("· \(entry.activeItem?.filterCode ?? "UV") · \(entry.activeItem?.toningCode ?? "SILVER")")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(inkSecondary)
                                .lineLimit(1)
                        }
                        HStack(spacing: 8) {
                            Text(formattedDate(entry.activeItem?.capturedAt ?? entry.date))
                                .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                                .foregroundStyle(inkSecondary)
                                .monospacedDigit()
                            if !entry.effectiveHideMark {
                                brandPlaque(isDark: isDarkMount)
                            }
                        }
                    }
                    Spacer(minLength: 6)
                    if entry.visibleItems.count > 1 {
                        printStepperBar(compact: false)
                    }
                }
            }
        }
        .padding(.top, topPad)
        .padding(.horizontal, sidePad)
        .padding(.bottom, bottomPad)
    }

    // MARK: - StandBy Mode: Darkroom Safelight Bedside Gallery + Monospaced Clock (06)

    private var standBySafelightView: some View {
        let thumb = previewThumbOverride ?? Ag47WidgetThumbLoader.loadImage(for: entry.activeItem)
        return GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                Color.clear.overlay {
                    if let thumb {
                        Image(uiImage: thumb)
                            .resizable()
                            .ag47FullColorAccented()
                            .scaledToFill()
                    } else {
                        Ag47WidgetPalette.safelightBg
                    }
                }
                .clipped()
                .frame(width: geo.size.width, height: geo.size.height)

                LinearGradient(
                    colors: [.black.opacity(0.14), .black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 4) {
                    Spacer()
                    if entry.config.showStandByClock {
                        Text(entry.date, style: .time)
                            .font(.system(size: family == .systemSmall ? 30 : 40, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Ag47WidgetPalette.safelightRed)
                            .widgetAccentable(true)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Ag47WidgetPalette.pilotCrimson)
                            .frame(width: 5, height: 5)
                            .widgetAccentable(true)
                        Text("\(entry.activeItem?.stockCode ?? entry.snapshot.activeStockCode) · \(entry.activeItem?.filterCode ?? "UV")")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(1)
                        Spacer()
                        if !entry.effectiveHideMark {
                            Text("Ag47")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white.opacity(0.62))
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    // MARK: - 7 Authentic Museum Mount Frame Renderer (Incl. 05 135 Sprocket Film Strip)

    @ViewBuilder
    private func framedPhoto(thumb: UIImage?, mount: Ag47WidgetMountStyle, cornerRadius: CGFloat) -> some View {
        let basePhoto = Color.clear.overlay {
            if let thumb {
                Image(uiImage: thumb)
                    .resizable()
                    .ag47FullColorAccented()
                    .scaledToFill()
            } else {
                ZStack {
                    Color(red: 0.09, green: 0.095, blue: 0.105)
                    VStack(spacing: 5) {
                        Image(systemName: "camera.aperture")
                            .font(.system(size: 20, weight: .light))
                            .foregroundStyle(.white.opacity(0.42))
                        Text(Ag47WidgetL10n.tr("widget.empty_gallery", langRaw: entry.langRaw))
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }
                }
            }
        }
        .clipped()

        switch mount {
        case .handFiled:
            basePhoto
                .padding(2.5)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.85), lineWidth: 1.5)
                )
        case .perforated135:
            VStack(spacing: 3.5) {
                sprocketRow(frameLabel: "36A")
                basePhoto
                    .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                sprocketRow(frameLabel: "Ag47")
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.6)
            )
        case .doubleRule:
            basePhoto
                .padding(4)
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.55), lineWidth: 0.7)
                )
                .padding(2.5)
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.25), lineWidth: 0.6)
                )
        default:
            basePhoto
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            Color.black.opacity(isDarkMount ? 0.35 : 0.10),
                            lineWidth: 0.6
                        )
                )
        }
    }

    private func sprocketRow(frameLabel: String) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<7, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 1.3, style: .continuous)
                    .fill(Color.white.opacity(0.70))
                    .frame(width: 9, height: 5)
                if idx == 3 {
                    Text(frameLabel)
                        .font(.system(size: 6.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Ag47WidgetPalette.filmAmber.opacity(0.88))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }

    // MARK: - Pure ‹ / › Exhibition Print Stepper

    private func printStepperBar(compact: Bool) -> some View {
        let onDark = isDarkMount || !isFullColor
        let bg = onDark ? Color.white.opacity(0.10) : Color.black.opacity(0.065)
        let fg = onDark ? Ag47WidgetPalette.satinTitanium : Ag47WidgetPalette.barytaInkPrimary
        return HStack(spacing: 6) {
            Button(intent: Ag47GalleryStepIntent(delta: -1)) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(fg)
                    .frame(width: compact ? 26 : 30, height: 22)
                    .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)

            Button(intent: Ag47GalleryStepIntent(delta: 1)) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(fg)
                    .frame(width: compact ? 26 : 30, height: 22)
                    .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Sub-Components & Helpers

    private func tonalSwatchStrip(steps: Int, toning: String) -> some View {
        HStack(spacing: 1) {
            ForEach(0..<steps, id: \.self) { idx in
                let t = Double(idx) / Double(max(1, steps - 1))
                let shade: Color = switch toning {
                case "SELENIUM":
                    Color(red: t * 0.94 + 0.03, green: t * 0.92 + 0.03, blue: min(1.0, t * 0.98 + 0.05))
                case "WARM":
                    Color(red: min(1.0, t * 0.99 + 0.05), green: t * 0.95 + 0.04, blue: t * 0.88 + 0.02)
                default:
                    Color(white: 0.08 + t * 0.84)
                }
                Rectangle().fill(shade)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }

    private func brandPlaque(isDark: Bool) -> some View {
        HStack(spacing: 3) {
            Circle()
                .fill(Ag47WidgetPalette.pilotCrimson)
                .frame(width: 4, height: 4)
                .widgetAccentable(true)
            Text("Ag47")
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(isDark ? Ag47WidgetPalette.titaniumMuted : Ag47WidgetPalette.barytaInkMuted)
        }
    }

    private var inkPrimary: Color {
        if !isFullColor { return .primary }
        return isDarkMount ? Ag47WidgetPalette.satinTitanium : Ag47WidgetPalette.barytaInkPrimary
    }

    private var inkSecondary: Color {
        if !isFullColor { return .secondary }
        return isDarkMount ? Ag47WidgetPalette.titaniumMuted : Ag47WidgetPalette.barytaInkMuted
    }

    private var smallCaptionText: String {
        guard let item = entry.activeItem else { return entry.snapshot.activeStockCode }
        return "\(item.stockCode) · \(item.filterCode)"
    }

    private var archiveCounterLabel: String {
        let total = max(1, entry.visibleItems.count)
        return String(format: "%02d/%02d ARCHIVE", entry.activeIndex + 1, total)
    }

    private var mediumSpecSubtitle: String {
        guard let item = entry.activeItem else { return "35mm · UV" }
        return "\(item.filterCode) · \(item.toningCode)\n\(formattedDate(item.capturedAt))"
    }

    private func formattedDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd"
        return f.string(from: date)
    }
}

// MARK: - Widget Definition

struct Ag47GalleryFrameWidget: Widget {
    let kind: String = Ag47AppGroup.galleryWidgetKind

    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: kind,
            intent: Ag47GalleryWidgetConfigIntent.self,
            provider: Ag47GalleryTimelineProvider()
        ) { entry in
            Ag47GalleryFrameWidgetView(entry: entry)
        }
        .configurationDisplayName(Ag47WidgetL10n.tr("widget.gallery.title"))
        .description(Ag47WidgetL10n.tr("widget.gallery.desc"))
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private extension Image {
    @ViewBuilder
    func ag47FullColorAccented() -> some View {
        if #available(iOS 18.0, *) {
            self.widgetAccentedRenderingMode(.fullColor)
        } else {
            self
        }
    }
}
