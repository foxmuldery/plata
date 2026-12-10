import SwiftUI
import WidgetKit

// MARK: - Timeline Entry & Provider

struct Ag47CameraDeckEntry: TimelineEntry {
    let date: Date
    let snapshot: Ag47EcosystemSnapshot

    var langRaw: String { snapshot.appLanguageRaw }
}

struct Ag47CameraDeckTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> Ag47CameraDeckEntry {
        Ag47CameraDeckEntry(date: Date(), snapshot: .fallback)
    }

    func getSnapshot(in context: Context, completion: @escaping (Ag47CameraDeckEntry) -> Void) {
        completion(Ag47CameraDeckEntry(date: Date(), snapshot: Ag47SharedStore.loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Ag47CameraDeckEntry>) -> Void) {
        let entry = Ag47CameraDeckEntry(date: Date(), snapshot: Ag47SharedStore.loadSnapshot())
        // Event-driven reloads from main app; gentle 6-hour safety refresh keeps budget well under 40/day.
        let next = Calendar.current.date(byAdding: .hour, value: 6, to: Date()) ?? Date().addingTimeInterval(21600)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

// MARK: - Precision German Top-Plate Camera Deck View (Default / Dark / Tinted / Liquid Glass Clear)

struct Ag47CameraDeckWidgetView: View {
    let entry: Ag47CameraDeckEntry
    var previewFamily: WidgetFamily? = nil
    var previewAccentedGlass: Bool = false
    var previewApplyContainerBackground: Bool = false

    @Environment(\.widgetFamily) private var envFamily
    @Environment(\.widgetRenderingMode) private var renderingMode

    private var family: WidgetFamily { previewFamily ?? envFamily }
    private var isFullColor: Bool { !previewAccentedGlass && renderingMode == .fullColor }

    var body: some View {
        Group {
            if family == .systemSmall {
                smallDeckLayout
            } else {
                mediumDeckLayout
            }
        }
        .background {
            if previewApplyContainerBackground {
                deckBackground
            }
        }
        .containerBackground(for: .widget) {
            deckBackground
        }
    }

    @ViewBuilder
    private var deckBackground: some View {
        if isFullColor {
            ZStack {
                LinearGradient(
                    colors: [Ag47WidgetPalette.obsidianTop, Ag47WidgetPalette.obsidianMid, Ag47WidgetPalette.obsidianDeep],
                    startPoint: .top,
                    endPoint: .bottom
                )
                VStack {
                    LinearGradient(
                        colors: [.clear, .white.opacity(0.20), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(height: 0.75)
                    Spacer()
                }
            }
        } else {
            Color.clear
        }
    }

    // MARK: - Small Deck (Zero-Misclick Dual Large CNC Keys per Things 3 Rule)

    private var smallDeckLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 6) {
                Circle()
                    .fill(Ag47WidgetPalette.pilotCrimson)
                    .frame(width: 6.5, height: 6.5)
                    .widgetAccentable(true)
                Text("Ag47")
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                Spacer(minLength: 4)
                Text(entry.snapshot.activeFilterCode)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.white.opacity(isFullColor ? 0.16 : 0.28), lineWidth: 0.6)
                    )
            }

            Text(entry.snapshot.activeStockCode)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                .lineLimit(1)

            Spacer(minLength: 2)

            HStack(spacing: 8) {
                Link(destination: Ag47DeepLink.shoot(memorySlot: nil).url) {
                    let activeTag = entry.snapshot.activeMemoryIndex.map { "M\($0 + 1)" } ?? "RAW"
                    smallKeyCard(
                        icon: "camera.aperture",
                        title: Ag47WidgetL10n.tr("widget.shoot", langRaw: entry.langRaw),
                        badge: activeTag,
                        isPrimary: true
                    )
                }

                Link(destination: Ag47DeepLink.superSnap.url) {
                    let countBadge = entry.snapshot.superSnapShotCount > 0
                        ? "\(entry.snapshot.superSnapShotCount)/\(entry.snapshot.superSnapCapacity)"
                        : entry.snapshot.superSnapFocusLabel
                    smallKeyCard(
                        icon: "viewfinder",
                        title: Ag47WidgetL10n.tr("widget.supersnap", langRaw: entry.langRaw),
                        badge: countBadge,
                        isPrimary: false
                    )
                }
            }
        }
        .padding(14)
    }

    private func smallKeyCard(icon: String, title: String, badge: String?, isPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isPrimary && isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                Spacer(minLength: 2)
                if isPrimary {
                    Circle()
                        .fill(Ag47WidgetPalette.pilotCrimson)
                        .frame(width: 4.5, height: 4.5)
                        .widgetAccentable(true)
                }
            }
            Spacer(minLength: 2)
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let badge {
                Text(badge)
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                    .lineLimit(1)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, minHeight: 66, maxHeight: 66, alignment: .leading)
        .background(keyFill(active: isPrimary))
        .overlay(keyStroke(active: isPrimary))
    }

    // MARK: - Medium Deck (4-Key M1 / M2 / M3 / Darkroom CNC Top-Plate)

    private var mediumDeckLayout: some View {
        let slots = resolvedThreeSlots
        return VStack(spacing: 11) {
            // Top Engraved Plate Header
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Ag47WidgetPalette.pilotCrimson)
                        .frame(width: 6.5, height: 6.5)
                        .widgetAccentable(true)
                    Text("Ag47")
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                    Text("CAMERA DECK")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                }

                Spacer(minLength: 6)

                Link(destination: Ag47DeepLink.superSnap.url) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Ag47WidgetPalette.pilotCrimson)
                            .frame(width: 5, height: 5)
                            .widgetAccentable(true)
                        Text("SUPER \(entry.snapshot.superSnapShotCount)/\(entry.snapshot.superSnapCapacity)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Color.white.opacity(isFullColor ? 0.07 : 0.14),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(isFullColor ? 0.14 : 0.28), lineWidth: 0.6)
                    )
                }
            }

            // Four Precision CNC Keys: M1 · M2 · M3 · Darkroom
            HStack(spacing: 8) {
                ForEach(slots) { slot in
                    let isActive = entry.snapshot.activeMemoryIndex == slot.slotIndex
                    let showAgPlusBadge = slot.requiresAg47Plus && !entry.snapshot.hasAg47Plus
                    Link(destination: Ag47DeepLink.shoot(memorySlot: slot.slotIndex).url) {
                        memoryKeyCard(slot: slot, isActive: isActive, showAgPlusBadge: showAgPlusBadge)
                    }
                }

                Link(destination: Ag47DeepLink.darkroomLatest.url) {
                    darkroomKeyCard
                }
            }
        }
        .padding(14)
    }

    private func memoryKeyCard(slot: Ag47MemorySlotSnapshot, isActive: Bool, showAgPlusBadge: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(slot.label)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                    .widgetAccentable(isActive)
                Spacer(minLength: 2)
                if isActive {
                    Circle()
                        .fill(Ag47WidgetPalette.pilotCrimson)
                        .frame(width: 5, height: 5)
                        .widgetAccentable(true)
                } else if showAgPlusBadge {
                    Text("Ag+")
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 1.5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.5)
                        )
                }
            }

            Spacer(minLength: 4)

            Text(shortStockLabel(slot.stockCode))
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium.opacity(0.92) : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text("\(slot.focalMM)mm · \(slot.filterCode)")
                .font(.system(size: 8.5, weight: .regular, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(keyFill(active: isActive))
        .overlay(keyStroke(active: isActive))
    }

    private var darkroomKeyCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(Ag47WidgetL10n.tr("widget.darkroom", langRaw: entry.langRaw))
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
            }

            Spacer(minLength: 4)

            Text("DARKROOM")
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.satinTitanium.opacity(0.82) : .primary)
                .lineLimit(1)

            Text(Ag47WidgetL10n.tr("widget.recent_neg", langRaw: entry.langRaw))
                .font(.system(size: 8.5, weight: .regular, design: .monospaced))
                .foregroundStyle(isFullColor ? Ag47WidgetPalette.titaniumMuted : .secondary)
                .lineLimit(1)
                .padding(.top, 2)
        }
        .padding(9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(keyFill(active: false))
        .overlay(keyStroke(active: false))
    }

    // MARK: - Key Surface Styling (Adapts Cleanly to Liquid Glass Clear)

    private func keyFill(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(
                isFullColor
                ? AnyShapeStyle(LinearGradient(
                    colors: [
                        Color.white.opacity(active ? 0.11 : 0.06),
                        Color.white.opacity(active ? 0.04 : 0.02),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ))
                : AnyShapeStyle(Color.white.opacity(active ? 0.16 : 0.07))
            )
    }

    private func keyStroke(active: Bool) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(
                active
                ? (isFullColor ? Ag47WidgetPalette.pilotCrimson.opacity(0.68) : Color.primary.opacity(0.55))
                : Color.white.opacity(isFullColor ? 0.11 : 0.24),
                lineWidth: active ? 1.0 : 0.65
            )
    }

    private var resolvedThreeSlots: [Ag47MemorySlotSnapshot] {
        let base = entry.snapshot.memorySlots
        if base.count >= 3 { return Array(base.prefix(3)) }
        return Ag47EcosystemSnapshot.fallback.memorySlots
    }

    private func shortStockLabel(_ code: String) -> String {
        code.replacingOccurrences(of: "INSTANT ", with: "INST ")
    }
}

// MARK: - Widget Definition

struct Ag47CameraDeckWidget: Widget {
    let kind: String = Ag47AppGroup.cameraDeckWidgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Ag47CameraDeckTimelineProvider()) { entry in
            Ag47CameraDeckWidgetView(entry: entry)
        }
        .configurationDisplayName(Ag47WidgetL10n.tr("widget.deck.title"))
        .description(Ag47WidgetL10n.tr("widget.deck.desc"))
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}
