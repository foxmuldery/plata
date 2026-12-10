import AppIntents
import SwiftUI
import WidgetKit

// MARK: - iOS 18+ Control Center / Lock Screen Bottom / Action Button Controls

@available(iOS 18.0, *)
struct Ag47ShootControlConfigIntent: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Ag47 Camera Shortcut"

    @Parameter(title: "Memory Bank", default: .active)
    var memoryBank: Ag47MemorySlotOption
}

@available(iOS 18.0, *)
struct Ag47ShootControl: ControlWidget {
    static let kind = "com.plata.darkroom.control.shoot"

    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(
            kind: Self.kind,
            intent: Ag47ShootControlConfigIntent.self
        ) { config in
            ControlWidgetButton(action: OpenAg47CameraIntent(memoryBank: config.memoryBank)) {
                Label {
                    Text(config.memoryBank == .active
                         ? Ag47WidgetL10n.tr("control.shoot.title")
                         : "Ag47 · \(config.memoryBank.rawValue)")
                } icon: {
                    Image(systemName: "camera.aperture")
                }
            }
        }
        .displayName(LocalizedStringResource(stringLiteral: Ag47WidgetL10n.tr("control.shoot.title")))
        .description("Launch Ag47 monochrome camera directly from Control Center, Lock Screen, or Action Button.")
    }
}

@available(iOS 18.0, *)
struct Ag47SuperSnapControl: ControlWidget {
    static let kind = "com.plata.darkroom.control.supersnap"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenAg47SuperSnapIntent()) {
                Label {
                    Text(Ag47WidgetL10n.tr("control.supersnap.title"))
                } icon: {
                    Image(systemName: "viewfinder")
                }
            }
        }
        .displayName(LocalizedStringResource(stringLiteral: Ag47WidgetL10n.tr("control.supersnap.title")))
        .description("Jump straight into Ag47 SuperSnap zone-focus blind roll.")
    }
}

@available(iOS 18.0, *)
struct Ag47DarkroomControl: ControlWidget {
    static let kind = "com.plata.darkroom.control.darkroom"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenAg47DarkroomIntent()) {
                Label {
                    Text(Ag47WidgetL10n.tr("control.darkroom.title"))
                } icon: {
                    Image(systemName: "slider.horizontal.3")
                }
            }
        }
        .displayName(LocalizedStringResource(stringLiteral: Ag47WidgetL10n.tr("control.darkroom.title")))
        .description("Open your latest negative inside the Ag47 silver-gelatin darkroom.")
    }
}
