import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// MARK: - Design Tokens (German Optical Instrument × Museum Baryta Gallery)

enum Ag47WidgetPalette {
    static let barytaPaper      = Color(red: 0.957, green: 0.953, blue: 0.933) // #F4F3EE warm archival baryta
    static let barytaInkPrimary = Color(red: 0.110, green: 0.118, blue: 0.133) // #1C1E22
    static let barytaInkMuted   = Color(red: 0.369, green: 0.380, blue: 0.400) // #5E6166
    static let obsidianTop      = Color(red: 0.137, green: 0.145, blue: 0.165) // #23252A
    static let obsidianMid      = Color(red: 0.078, green: 0.082, blue: 0.094) // #141518
    static let obsidianDeep     = Color(red: 0.047, green: 0.051, blue: 0.059) // #0C0D0F
    static let satinTitanium    = Color(red: 0.918, green: 0.929, blue: 0.949) // #EAEDF2
    static let titaniumMuted    = Color(red: 0.549, green: 0.573, blue: 0.616) // #8C929D
    static let pilotCrimson     = Color(red: 0.784, green: 0.137, blue: 0.173) // #C8232C
    static let safelightRed     = Color(red: 0.851, green: 0.220, blue: 0.259) // #D93842
    static let safelightMuted   = Color(red: 0.620, green: 0.240, blue: 0.270)
    static let safelightBg      = Color(red: 0.031, green: 0.016, blue: 0.020) // #080405
}

// MARK: - Timeline Entry & Provider

struct Ag47GalleryEntry: TimelineEntry {
    let date: Date
    let snapshot: Ag47EcosystemSnapshot
    let manifest: Ag47GalleryManifest
    let interactiveState: Ag47WidgetInteractiveState
    let config: Ag47GalleryWidgetConfigIntent
    let solar: Ag47SolarReading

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
        // Pre-bake 4 solar-compass & gallery checkpoints across the next 12 hours (respects 40–70/day budget).
        var entries: [Ag47GalleryEntry] = []
        for hourOffset in [0, 3, 6, 12] {
            let entryDate = Calendar.current.date(byAdding: .hour, value: hourOffset, to: now) ?? now
            entries.append(makeEntry(date: entryDate, config: configuration))
        }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func makeEntry(date: Date, config: Ag47GalleryWidgetConfigIntent) -> Ag47GalleryEntry {
        let snapshot = Ag47SharedStore.loadSnapshot()
        let manifest = Ag47SharedStore.loadGalleryManifest()
        let state = Ag47SharedStore.loadWidgetState()
        let solar = Ag47SolarLightCompass.evaluate(
            date: date,
            latitudeDeg: snapshot.approximateLatitude ?? 35.0
        )
        return Ag47GalleryEntry(
            date: date,
            snapshot: snapshot,
            manifest: manifest,
            interactiveState: state,
            config: config,
            solar: solar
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

// MARK: - Main Widget View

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

    private var activeFace: Ag47GalleryFaceMode {
        // Small widget stays single-focus & zero-misclick per Calm Technology / Things 3 philosophy.
        family == .systemSmall ? .print : entry.interactiveState.faceMode
    }

    private var rootDeepLink: URL {
        if activeFace == .compass {
            return Ag47DeepLink.shoot(memorySlot: nil).url
        }
        return Ag47DeepLink.printRoom(negativeId: entry.activeItem?.id).url
    }

    var body: some View {
        Group {
            if !showsBackground {
                standBySafelightView
            } else {
                switch activeFace {
                case .print:
                    frontPrintView
                case .notes:
                    backDarkroomNotesView
                case .compass:
                    offlineSolarCompassView
                }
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

    // MARK: - Background Surface (4-Mode Safe: Default / Dark / Tinted / iOS 26 Clear)

    @ViewBuilder
    private var widgetBackground: some View {
        if !showsBackground {
            Ag47WidgetPalette.safelightBg
        } else if !isFullColor {
            // In iOS 18 Tinted & iOS 26 Liquid Glass Clear, let the system glass carry the surface.
            Color.clear
        } else if activeFace == .notes || activeFace == .compass {
            LinearGradient(
                colors: [Ag47WidgetPalette.obsidianTop, Ag47WidgetPalette.obsidianMid, Ag47WidgetPalette.obsidianDeep],
                startPoint: .top,
                endPoint: .bottom
            )
        } else if isDarkMount {
            Ag47WidgetPalette.obsidianMid
        } else {
            Ag47WidgetPalette.barytaPaper
        }
    }

    // MARK: - Face 1: Museum Exhibition Front Print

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
        return HStack(spacing: mount == .fullBleed ? 0 : 13) {
            framedPhoto(thumb: thumb, mount: mount, cornerRadius: photoCorner)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1.35)

            if mount != .fullBleed {
                VStack(alignment: .leading, spacing: 0) {
                    // Archive Index Counter
                    HStack(spacing: 4) {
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
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(inkPrimary)
                        .lineLimit(1)
                        .padding(.top, 5)

                    Text(mediumSpecSubtitle)
                        .font(.system(size: 9.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(inkSecondary)
                        .lineLimit(2)
                        .padding(.top, 3)

                    // 5-Step Silver-Gelatin Tonal Swatch Bar
                    tonalSwatchStrip(steps: 5, toning: entry.activeItem?.toningCode ?? "SILVER")
                        .frame(height: 5)
                        .padding(.top, 8)

                    Spacer(minLength: 6)

                    // Interactive Print Locket Stepper + Flip to Pencil Notes / Light Compass
                    locketControlBar(compact: true)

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
                    .padding(.top, 6)
                }
                .frame(width: 118)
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
        return VStack(spacing: 12) {
            framedPhoto(thumb: thumb, mount: mount, cornerRadius: mount == .fullBleed ? 0 : 5)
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
                    locketControlBar(compact: false)
                }
            }
        }
        .padding(.top, topPad)
        .padding(.horizontal, sidePad)
        .padding(.bottom, bottomPad)
    }

    // MARK: - Face 2: Back-of-Print Archival Darkroom Pencil Notes

    private var backDarkroomNotesView: some View {
        let item = entry.activeItem
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Ag47WidgetPalette.pilotCrimson)
                        .frame(width: 5.5, height: 5.5)
                        .widgetAccentable(true)
                    Text(Ag47WidgetL10n.tr("widget.notes_header", langRaw: entry.langRaw))
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(item?.toningCode ?? "SILVER")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Ag47WidgetPalette.pilotCrimson)
                    .widgetAccentable(true)
            }

            // 2×2 Darkroom Vernier Telemetry Grid
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(item?.stockCode ?? entry.snapshot.activeStockCode)
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                    Text("\(item?.filterCode ?? "UV") · \(item?.formatLabel ?? "3:4") · \(formattedDate(item?.capturedAt ?? entry.date))")
                        .font(.system(size: 10, weight: .regular, design: .monospaced))
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                    tonalSwatchStrip(steps: 7, toning: item?.toningCode ?? "SILVER")
                        .frame(height: 6)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(spacing: 5) {
                    HStack(spacing: 6) {
                        telemetryPill("HL", value: item?.highlights ?? 0)
                        telemetryPill("SH", value: item?.shadows ?? 0)
                    }
                    HStack(spacing: 6) {
                        telemetryPill("GR", value: item?.grade ?? 0)
                        telemetryPill("GN", value: item?.grain ?? 0)
                    }
                }
                .frame(width: 126)
            }

            Spacer(minLength: 2)

            HStack {
                Text(Ag47WidgetL10n.tr("widget.reprint", langRaw: entry.langRaw))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium.opacity(0.85) : .primary)
                Spacer()
                faceCycleButton(onDark: true)
            }
        }
        .padding(14)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    style: StrokeStyle(lineWidth: 0.8, dash: [4, 3])
                )
                .foregroundStyle(Color.white.opacity(isFullColor ? 0.14 : 0.25))
                .padding(5)
        )
    }

    // MARK: - Face 3: Offline B&W Solar Light Ratio & Shadow-Length Compass (Zero Network)

    private var offlineSolarCompassView: some View {
        let s = entry.solar
        let windowKey: String = switch s.windowKind {
        case .hardLongShadow: "widget.compass_hard"
        case .softDirectional: "widget.compass_soft"
        case .highOverhead: "widget.compass_noon"
        case .blueHourNight: "widget.compass_night"
        }
        let shadowLabel: String = if let ratio = s.shadowRatio {
            String(format: "%@ %.1f×", Ag47WidgetL10n.tr("widget.shadow_ratio", langRaw: entry.langRaw), ratio)
        } else {
            "ISO 3200+"
        }

        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Ag47WidgetPalette.pilotCrimson)
                        .frame(width: 5.5, height: 5.5)
                        .widgetAccentable(true)
                    Text(Ag47WidgetL10n.tr("widget.compass_title", langRaw: entry.langRaw))
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(String(format: "%.0f° · %@", max(0, s.solarAltitudeDeg), shadowLabel))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(s.windowKind == .hardLongShadow ? Ag47WidgetPalette.pilotCrimson : (isFullColor ? Ag47WidgetPalette.satinTitanium : .primary))
                    .monospacedDigit()
                    .widgetAccentable(s.windowKind == .hardLongShadow)
            }

            // Minimalist Astronomical Solar Altitude Arc
            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height
                let baseline = h - 6
                let amp = max(12, h - 14)

                ZStack {
                    // Horizon dotted rule
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: baseline))
                        p.addLine(to: CGPoint(x: w, y: baseline))
                    }
                    .stroke(style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                    .foregroundStyle(Color.white.opacity(0.18))

                    // Daylight sun altitude path
                    Path { p in
                        for (idx, norm) in s.arcPoints.enumerated() {
                            let x = w * CGFloat(idx) / CGFloat(max(1, s.arcPoints.count - 1))
                            let y = baseline - CGFloat(norm) * amp
                            if idx == 0 { p.move(to: CGPoint(x: x, y: y)) }
                            else { p.addLine(to: CGPoint(x: x, y: y)) }
                        }
                    }
                    .stroke(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

                    // Highlight morning & afternoon hard-light long-shadow bands on the arc (0.08..0.38 height)
                    Path { p in
                        var penDown = false
                        for (idx, norm) in s.arcPoints.enumerated() {
                            let x = w * CGFloat(idx) / CGFloat(max(1, s.arcPoints.count - 1))
                            let y = baseline - CGFloat(norm) * amp
                            if norm >= 0.08 && norm <= 0.40 {
                                if !penDown { p.move(to: CGPoint(x: x, y: y)); penDown = true }
                                else { p.addLine(to: CGPoint(x: x, y: y)) }
                            } else {
                                penDown = false
                            }
                        }
                    }
                    .stroke(Ag47WidgetPalette.pilotCrimson.opacity(0.75), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                    .widgetAccentable(true)

                    // Current sun indicator dot
                    let idxF = s.normalizedDayProgress * Double(max(1, s.arcPoints.count - 1))
                    let idx0 = min(s.arcPoints.count - 1, max(0, Int(floor(idxF))))
                    let idx1 = min(s.arcPoints.count - 1, idx0 + 1)
                    let frac = idxF - Double(idx0)
                    let normY = s.arcPoints[idx0] * (1.0 - frac) + s.arcPoints[idx1] * frac
                    let sunX = w * CGFloat(s.normalizedDayProgress)
                    let sunY = baseline - CGFloat(normY) * amp

                    Circle()
                        .fill(Ag47WidgetPalette.pilotCrimson.opacity(0.26))
                        .frame(width: 14, height: 14)
                        .position(x: sunX, y: sunY)
                    Circle()
                        .fill(Ag47WidgetPalette.pilotCrimson)
                        .frame(width: 6.5, height: 6.5)
                        .position(x: sunX, y: sunY)
                        .widgetAccentable(true)
                }
            }
            .frame(maxHeight: .infinity)

            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Ag47WidgetL10n.tr(windowKey, langRaw: entry.langRaw))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                        .lineLimit(1)
                    Text("\(Ag47WidgetL10n.tr("widget.recommended", langRaw: entry.langRaw)): \(s.recommendedStock) · \(s.recommendedFilter)")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                faceCycleButton(onDark: true)
            }
        }
        .padding(14)
    }

    // MARK: - StandBy Mode: Darkroom Safelight Bedside Gallery + Monospaced Clock

    private var standBySafelightView: some View {
        let thumb = previewThumbOverride ?? Ag47WidgetThumbLoader.loadImage(for: entry.activeItem)
        return GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                if let thumb {
                    Image(uiImage: thumb)
                        .resizable()
                        .ag47FullColorAccented()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else {
                    Ag47WidgetPalette.safelightBg
                }

                // Subtle darkroom vignette for crisp legibility at night & in iOS StandBy Night Mode
                LinearGradient(
                    colors: [.black.opacity(0.15), .black.opacity(0.76)],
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

    // MARK: - 7 Authentic Museum Mount Frame Renderer

    @ViewBuilder
    private func framedPhoto(thumb: UIImage?, mount: Ag47WidgetMountStyle, cornerRadius: CGFloat) -> some View {
        // Color.clear.overlay enforces strict layout bounds so scaledToFill NEVER pushes landscape images outside the widget frame.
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
                        .foregroundStyle(Color(red: 0.85, green: 0.73, blue: 0.45).opacity(0.85))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }

    // MARK: - Interactive Print Locket Controls (Light AppIntent, Zero Lag)

    private func locketControlBar(compact: Bool) -> some View {
        let onDark = isDarkMount || !isFullColor
        let bg = onDark ? Color.white.opacity(0.11) : Color.black.opacity(0.07)
        let fg = onDark ? Ag47WidgetPalette.satinTitanium : Ag47WidgetPalette.barytaInkPrimary
        return HStack(spacing: 5) {
            if entry.visibleItems.count > 1 {
                Button(intent: Ag47GalleryStepIntent(delta: -1)) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(fg)
                        .frame(width: compact ? 22 : 26, height: 22)
                        .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                Button(intent: Ag47GalleryStepIntent(delta: 1)) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(fg)
                        .frame(width: compact ? 22 : 26, height: 22)
                        .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            faceCycleButton(onDark: onDark)
        }
    }

    private func faceCycleButton(onDark: Bool) -> some View {
        let pillBg = onDark ? Color.white.opacity(0.14) : Ag47WidgetPalette.obsidianMid
        let pillFg = onDark ? Ag47WidgetPalette.satinTitanium : Ag47WidgetPalette.barytaPaper
        return Button(intent: Ag47GalleryCycleFaceIntent()) {
            HStack(spacing: 3) {
                Image(systemName: activeFace == .compass ? "photo" : (activeFace == .notes ? "sun.horizon" : "doc.text"))
                    .font(.system(size: 8.5, weight: .semibold))
                Text(Ag47WidgetL10n.tr("widget.notes_back", langRaw: entry.langRaw))
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
            }
            .foregroundStyle(isFullColor ? pillFg : .primary)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(
                isFullColor ? pillBg : Color.white.opacity(0.14),
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sub-Components & Helpers

    private func telemetryPill(_ label: String, value: Float) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
            Spacer(minLength: 2)
            Text(String(format: "%+.1f", value))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            Color.white.opacity(isFullColor ? 0.06 : 0.12),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
    }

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
