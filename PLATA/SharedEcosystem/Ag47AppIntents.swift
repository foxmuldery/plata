import AppIntents
import Foundation
import WidgetKit

// MARK: - Memory Bank Parameter for Action Button / Control Center / Shortcuts

enum Ag47MemorySlotOption: String, AppEnum {
    case active = "LAST"
    case m1 = "M1"
    case m2 = "M2"
    case m3 = "M3"

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Memory Bank")
    }

    static var caseDisplayRepresentations: [Ag47MemorySlotOption: DisplayRepresentation] {
        [
            .active: DisplayRepresentation(title: "Last Used"),
            .m1: DisplayRepresentation(title: "M1"),
            .m2: DisplayRepresentation(title: "M2 (Ag47+)"),
            .m3: DisplayRepresentation(title: "M3 (Ag47+)"),
        ]
    }

    var slotIndex: Int? {
        switch self {
        case .active: return nil
        case .m1: return 0
        case .m2: return 1
        case .m3: return 2
        }
    }
}

// MARK: - 3 Core Launch AppIntents (Action Button, Siri, Spotlight & Control Center)

struct OpenAg47CameraIntent: AppIntent {
    static let title: LocalizedStringResource = "Shoot with Ag47"
    static let description = IntentDescription("Launch Ag47 monochrome camera directly, optionally selecting memory bank M1–M3.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Memory Bank", default: .active)
    var memoryBank: Ag47MemorySlotOption

    init() {
        self.memoryBank = .active
    }

    init(memoryBank: Ag47MemorySlotOption) {
        self.memoryBank = memoryBank
    }

    func perform() async throws -> some IntentResult {
        Ag47PendingActionStore.enqueue(.shoot(memorySlot: memoryBank.slotIndex))
        return .result()
    }
}

struct OpenAg47SuperSnapIntent: AppIntent {
    static let title: LocalizedStringResource = "Ag47 SuperSnap Blind Roll"
    static let description = IntentDescription("Jump straight into Ag47 SuperSnap zone-focus blind roll street shooting.")
    static let openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        Ag47PendingActionStore.enqueue(.superSnap)
        return .result()
    }
}

struct OpenAg47DarkroomIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Latest Photo in Ag47 Darkroom"
    static let description = IntentDescription("Open your latest Ag47 negative directly inside the mechanical silver-gelatin darkroom.")
    static let openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult {
        Ag47PendingActionStore.enqueue(.darkroomLatest)
        return .result()
    }
}

// MARK: - Lightweight Interactive Widget-Only Intents (Never LiveActivityIntent -> Zero 3s Lag)

struct Ag47GalleryStepIntent: AppIntent {
    static let title: LocalizedStringResource = "Browse Gallery Print"
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Step")
    var delta: Int

    init() {
        self.delta = 1
    }

    init(delta: Int) {
        self.delta = delta
    }

    func perform() async throws -> some IntentResult {
        let manifest = Ag47SharedStore.loadGalleryManifest()
        let count = max(1, min(6, manifest.items.count))
        var state = Ag47SharedStore.loadWidgetState()
        let next = ((state.currentPhotoIndex + delta) % count + count) % count
        state.currentPhotoIndex = next
        state.faceMode = .print
        state.updatedAt = Date()
        Ag47SharedStore.saveWidgetState(state)
        WidgetCenter.shared.reloadTimelines(ofKind: Ag47AppGroup.galleryWidgetKind)
        return .result()
    }
}

struct Ag47GalleryCycleFaceIntent: AppIntent {
    static let title: LocalizedStringResource = "Flip Gallery Card Face"
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        var state = Ag47SharedStore.loadWidgetState()
        state.faceMode = state.faceMode.next
        state.updatedAt = Date()
        Ag47SharedStore.saveWidgetState(state)
        WidgetCenter.shared.reloadTimelines(ofKind: Ag47AppGroup.galleryWidgetKind)
        return .result()
    }
}

// MARK: - Widget Mount Configuration Enum & AppIntentConfiguration

enum Ag47WidgetMountOption: String, AppEnum {
    case galleryWhite
    case fullBleed
    case darkroomBlack
    case handFiled
    case perforated135
    case doubleRule
    case instantPlate

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Gallery Mount")
    }

    static var caseDisplayRepresentations: [Ag47WidgetMountOption: DisplayRepresentation] {
        [
            .galleryWhite: DisplayRepresentation(title: "Gallery White"),
            .fullBleed: DisplayRepresentation(title: "Full Bleed"),
            .darkroomBlack: DisplayRepresentation(title: "Darkroom Black (Ag47+)"),
            .handFiled: DisplayRepresentation(title: "Hand-Filed (Ag47+)"),
            .perforated135: DisplayRepresentation(title: "135 Sprocket (Ag47+)"),
            .doubleRule: DisplayRepresentation(title: "Double Rule (Ag47+)"),
            .instantPlate: DisplayRepresentation(title: "Instant Plate (Ag47+)"),
        ]
    }

    var mountStyle: Ag47WidgetMountStyle {
        Ag47WidgetMountStyle(rawValue: rawValue) ?? .galleryWhite
    }
}

struct Ag47GalleryWidgetConfigIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Configure Gallery Print Frame"
    static let description = IntentDescription("Choose mount style, signature visibility, and StandBy safelight clock.")

    @Parameter(title: "Mount Style", default: .galleryWhite)
    var mountStyle: Ag47WidgetMountOption

    @Parameter(title: "Hide • Ag47 Mark (Ag47+)", default: false)
    var hideBrandMark: Bool

    @Parameter(title: "StandBy Safelight Clock", default: true)
    var showStandByClock: Bool
}

// MARK: - System AppShortcutsProvider (Auto-Surfaces in Action Button, Shortcuts & Siri)

struct Ag47ShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenAg47SuperSnapIntent(),
            phrases: [
                "Open \(.applicationName) SuperSnap",
                "Start \(.applicationName) blind roll",
            ],
            shortTitle: "Ag47 SuperSnap",
            systemImageName: "viewfinder"
        )
        AppShortcut(
            intent: OpenAg47CameraIntent(),
            phrases: [
                "Shoot monochrome with \(.applicationName)",
                "Open \(.applicationName) camera",
            ],
            shortTitle: "Ag47 Camera",
            systemImageName: "camera.aperture"
        )
        AppShortcut(
            intent: OpenAg47DarkroomIntent(),
            phrases: [
                "Open \(.applicationName) darkroom",
                "Develop latest photo in \(.applicationName)",
            ],
            shortTitle: "Ag47 Darkroom",
            systemImageName: "slider.horizontal.3"
        )
    }
}
