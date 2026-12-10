import Foundation

// MARK: - App Group Shared Container (Immutable Atomic JSON Mirror Only — Zero SQLite / 0xdead10cc Safe)

enum Ag47AppGroup {
    static let suiteId = "group.com.plata.darkroom"
    static let galleryWidgetKind = "com.plata.darkroom.widget.galleryFrame"
    static let cameraDeckWidgetKind = "com.plata.darkroom.widget.cameraDeck"

    static func containerURL(fileManager: FileManager = .default) -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: suiteId) {
            return groupURL
        }
        // Safe local fallback for unit tests / unsigned simulator environments.
        return fileManager.temporaryDirectory.appendingPathComponent("Ag47AppGroupFallback", isDirectory: true)
    }

    static func snapshotURL(baseURL: URL? = nil) -> URL {
        (baseURL ?? containerURL()).appendingPathComponent("ecosystem_snapshot.json")
    }

    static func galleryManifestURL(baseURL: URL? = nil) -> URL {
        (baseURL ?? containerURL()).appendingPathComponent("gallery_manifest.json")
    }

    static func widgetStateURL(baseURL: URL? = nil) -> URL {
        (baseURL ?? containerURL()).appendingPathComponent("widget_interactive_state.json")
    }

    static func pendingActionURL(baseURL: URL? = nil) -> URL {
        (baseURL ?? containerURL()).appendingPathComponent("pending_deep_link.json")
    }

    static func thumbsDirectoryURL(baseURL: URL? = nil) -> URL {
        (baseURL ?? containerURL()).appendingPathComponent("WidgetThumbs", isDirectory: true)
    }
}

// MARK: - Shared Snapshots

struct Ag47MemorySlotSnapshot: Codable, Equatable, Sendable, Identifiable {
    let slotIndex: Int      // 0 = M1, 1 = M2, 2 = M3
    let stockId: String
    let stockCode: String
    let filterCode: String
    let focalMM: Int
    let evBias: Float
    let formatLabel: String

    var id: Int { slotIndex }
    var label: String { "M\(slotIndex + 1)" }
    var requiresAg47Plus: Bool { slotIndex > 0 }
}

struct Ag47EcosystemSnapshot: Codable, Equatable, Sendable {
    var updatedAt: Date
    var appLanguageRaw: String
    var hasAg47Plus: Bool
    var activeStockCode: String
    var activeFilterCode: String
    var memorySlots: [Ag47MemorySlotSnapshot]
    var activeMemoryIndex: Int?
    var superSnapShotCount: Int
    var superSnapCapacity: Int
    var superSnapFocusLabel: String
    var superSnapStockCode: String
    var approximateLatitude: Double?

    static let fallback = Ag47EcosystemSnapshot(
        updatedAt: Date(),
        appLanguageRaw: "AUTO",
        hasAg47Plus: false,
        activeStockCode: "STREET 400",
        activeFilterCode: "UV",
        memorySlots: [
            Ag47MemorySlotSnapshot(slotIndex: 0, stockId: "mono_m", stockCode: "MONO 125", filterCode: "UV", focalMM: 35, evBias: 0.0, formatLabel: "3:4"),
            Ag47MemorySlotSnapshot(slotIndex: 1, stockId: "street_400", stockCode: "STREET 400", filterCode: "Y2", focalMM: 50, evBias: 0.0, formatLabel: "3:4"),
            Ag47MemorySlotSnapshot(slotIndex: 2, stockId: "street_hc", stockCode: "HI-CON 400", filterCode: "R25", focalMM: 28, evBias: -0.3, formatLabel: "3:2"),
        ],
        activeMemoryIndex: nil,
        superSnapShotCount: 0,
        superSnapCapacity: 36,
        superSnapFocusLabel: "2.5m",
        superSnapStockCode: "STREET 400",
        approximateLatitude: nil
    )
}

struct Ag47GalleryPrintItem: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let thumbFilename: String
    let stockCode: String
    let filterCode: String
    let toningCode: String
    let formatLabel: String
    let capturedAt: Date
    let highlights: Float
    let shadows: Float
    let grade: Float
    let grain: Float
    let noteTitle: String?
}

struct Ag47GalleryManifest: Codable, Equatable, Sendable {
    var updatedAt: Date
    var items: [Ag47GalleryPrintItem]

    static let empty = Ag47GalleryManifest(updatedAt: Date(), items: [])
}

enum Ag47GalleryFaceMode: String, Codable, Equatable, Sendable, CaseIterable {
    case print      // Front museum framed silver-gelatin print
    case notes      // Back-of-print archival darkroom pencil notes
    case compass    // Offline B&W solar light ratio & shadow-length compass

    var next: Ag47GalleryFaceMode {
        switch self {
        case .print: return .notes
        case .notes: return .compass
        case .compass: return .print
        }
    }
}

struct Ag47WidgetInteractiveState: Codable, Equatable, Sendable {
    var currentPhotoIndex: Int
    var faceMode: Ag47GalleryFaceMode
    var updatedAt: Date

    static let initial = Ag47WidgetInteractiveState(
        currentPhotoIndex: 0,
        faceMode: .print,
        updatedAt: Date()
    )
}

// MARK: - Gallery Mount Styles (Aligned 1:1 with Main App Print Room)

enum Ag47WidgetMountStyle: String, Codable, Equatable, Sendable, CaseIterable {
    case galleryWhite   // Free
    case fullBleed      // Free
    case darkroomBlack  // Ag47+
    case handFiled      // Ag47+
    case perforated135  // Ag47+
    case doubleRule     // Ag47+
    case instantPlate   // Ag47+

    var requiresAg47Plus: Bool {
        switch self {
        case .galleryWhite, .fullBleed:
            return false
        case .darkroomBlack, .handFiled, .perforated135, .doubleRule, .instantPlate:
            return true
        }
    }
}

// MARK: - Atomic JSON Store (Shared Read/Write without File Locks)

enum Ag47SharedStore {
    static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    @discardableResult
    static func write<T: Encodable>(_ value: T, to url: URL) -> Bool {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(value) else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func loadSnapshot(baseURL: URL? = nil) -> Ag47EcosystemSnapshot {
        read(Ag47EcosystemSnapshot.self, from: Ag47AppGroup.snapshotURL(baseURL: baseURL)) ?? .fallback
    }

    static func loadGalleryManifest(baseURL: URL? = nil) -> Ag47GalleryManifest {
        read(Ag47GalleryManifest.self, from: Ag47AppGroup.galleryManifestURL(baseURL: baseURL)) ?? .empty
    }

    static func loadWidgetState(baseURL: URL? = nil) -> Ag47WidgetInteractiveState {
        read(Ag47WidgetInteractiveState.self, from: Ag47AppGroup.widgetStateURL(baseURL: baseURL)) ?? .initial
    }

    @discardableResult
    static func saveWidgetState(_ state: Ag47WidgetInteractiveState, baseURL: URL? = nil) -> Bool {
        write(state, to: Ag47AppGroup.widgetStateURL(baseURL: baseURL))
    }
}

// MARK: - Deep Link & Intent Pending Action Router

enum Ag47DeepLink: Equatable, Sendable {
    case shoot(memorySlot: Int?)       // 0=M1, 1=M2, 2=M3, nil=last active
    case superSnap
    case darkroomLatest
    case printRoom(negativeId: String?)

    var url: URL {
        switch self {
        case .shoot(let slot):
            if let slot, (0...2).contains(slot) {
                return URL(string: "ag47://shoot?memory=M\(slot + 1)")!
            }
            return URL(string: "ag47://shoot")!
        case .superSnap:
            return URL(string: "ag47://supersnap?resume=1")!
        case .darkroomLatest:
            return URL(string: "ag47://darkroom?source=latest")!
        case .printRoom(let negId):
            if let negId, !negId.isEmpty,
               let encoded = negId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                return URL(string: "ag47://print?negId=\(encoded)")!
            }
            return URL(string: "ag47://print")!
        }
    }

    static func parse(_ url: URL) -> Ag47DeepLink? {
        guard url.scheme?.lowercased() == "ag47" else { return nil }
        let host = (url.host ?? "").lowercased()
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = Dictionary(
            uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name.lowercased(), value)
            }
        )
        switch host {
        case "shoot", "camera":
            if let mem = query["memory"]?.uppercased() {
                switch mem {
                case "M1", "1": return .shoot(memorySlot: 0)
                case "M2", "2": return .shoot(memorySlot: 1)
                case "M3", "3": return .shoot(memorySlot: 2)
                default: return .shoot(memorySlot: nil)
                }
            }
            return .shoot(memorySlot: nil)
        case "supersnap":
            return .superSnap
        case "darkroom":
            return .darkroomLatest
        case "print", "printroom":
            return .printRoom(negativeId: query["negid"])
        default:
            return nil
        }
    }
}

struct Ag47PendingDeepLinkPayload: Codable, Equatable, Sendable {
    let urlString: String
    let createdAt: Date
}

enum Ag47PendingActionStore {
    static func enqueue(_ link: Ag47DeepLink, baseURL: URL? = nil) {
        let payload = Ag47PendingDeepLinkPayload(urlString: link.url.absoluteString, createdAt: Date())
        Ag47SharedStore.write(payload, to: Ag47AppGroup.pendingActionURL(baseURL: baseURL))
    }

    static func consume(maxAgeSeconds: TimeInterval = 45, baseURL: URL? = nil) -> Ag47DeepLink? {
        let url = Ag47AppGroup.pendingActionURL(baseURL: baseURL)
        guard let payload = Ag47SharedStore.read(Ag47PendingDeepLinkPayload.self, from: url) else {
            return nil
        }
        try? FileManager.default.removeItem(at: url)
        guard Date().timeIntervalSince(payload.createdAt) <= maxAgeSeconds,
              let parsedURL = URL(string: payload.urlString) else {
            return nil
        }
        return Ag47DeepLink.parse(parsedURL)
    }
}

// MARK: - Offline B&W Solar Light Ratio & Shadow Compass (Zero Network, Zero Location Tracking)

enum Ag47LightWindowKind: String, Sendable, Equatable {
    case hardLongShadow     // 6° .. 22° — crisp directional street shadows
    case softDirectional    // 22° .. 46° — balanced architectural tonal separation
    case highOverhead       // > 46° — harsh noon top light
    case blueHourNight      // < 6° — low light / night high-ISO grain
}

struct Ag47SolarReading: Equatable, Sendable {
    let date: Date
    let solarAltitudeDeg: Double
    let shadowRatio: Double?           // length of shadow per 1.0 object height (nil when sun < 3°)
    let windowKind: Ag47LightWindowKind
    let recommendedStock: String
    let recommendedFilter: String
    let normalizedDayProgress: Double  // 0.0 (sunrise) .. 1.0 (sunset), clamped
    let nextGoldenTimeText: String     // e.g. "16:45"
    let arcPoints: [Double]            // 25 normalized altitude samples (0...1) from 05:00 to 21:00
}

enum Ag47SolarLightCompass {
    /// Computes pure offline solar elevation & monochrome light-ratio guidance from local calendar clock + timezone.
    /// Uses standard NOAA solar declination + hour-angle equations with zero network or GPS permissions.
    static func evaluate(
        date: Date = Date(),
        calendar: Calendar = .current,
        latitudeDeg: Double = 35.0
    ) -> Ag47SolarReading {
        let dayOfYear = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 172)
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let localHour = Double(comps.hour ?? 12) + Double(comps.minute ?? 0) / 60.0

        let altNow = solarAltitudeDegrees(dayOfYear: dayOfYear, localSolarHour: localHour, latitudeDeg: latitudeDeg)

        let shadowRatio: Double?
        if altNow >= 3.0 {
            let rad = altNow * .pi / 180.0
            shadowRatio = min(9.9, max(0.2, 1.0 / tan(rad)))
        } else {
            shadowRatio = nil
        }

        let window: Ag47LightWindowKind
        let stock: String
        let filter: String
        if altNow >= 6.0 && altNow <= 22.0 {
            window = .hardLongShadow
            stock = "HI-CON 400"
            filter = "R25"
        } else if altNow > 22.0 && altNow <= 46.0 {
            window = .softDirectional
            stock = "STREET 400"
            filter = "Y2"
        } else if altNow > 46.0 {
            window = .highOverhead
            stock = "MONO 125"
            filter = "O2"
        } else {
            window = .blueHourNight
            stock = "GRIT 3200"
            filter = "UV"
        }

        // Find sunrise & sunset hours to normalize day progress + afternoon hard-light start (altitude ~20°)
        var sunriseH = 6.0
        var sunsetH = 18.0
        var afternoonHardH = 16.5
        var foundSunrise = false
        for step in stride(from: 4.0, through: 22.0, by: 0.1) {
            let a = solarAltitudeDegrees(dayOfYear: dayOfYear, localSolarHour: step, latitudeDeg: latitudeDeg)
            if !foundSunrise && a >= 0.0 {
                sunriseH = step
                foundSunrise = true
            }
            if foundSunrise && a >= 0.0 {
                sunsetH = step
            }
            if step > 12.5 && a <= 20.0 && a >= 6.0 && afternoonHardH == 16.5 {
                afternoonHardH = step
            }
        }
        let span = max(1.0, sunsetH - sunriseH)
        let progress = min(1.0, max(0.0, (localHour - sunriseH) / span))

        let targetHour = (localHour < afternoonHardH) ? afternoonHardH : (sunriseH + 0.6)
        let hh = Int(targetHour) % 24
        let mm = Int(((targetHour - floor(targetHour)) * 60.0).rounded()) % 60
        let nextTime = String(format: "%02d:%02d", hh, mm)

        // 25 sample points across daylight arc for compact SwiftUI Path rendering
        let maxAlt = max(25.0, solarAltitudeDegrees(dayOfYear: dayOfYear, localSolarHour: 12.0, latitudeDeg: latitudeDeg))
        let arcPoints: [Double] = (0...24).map { i in
            let t = Double(i) / 24.0
            let h = sunriseH + t * span
            let a = solarAltitudeDegrees(dayOfYear: dayOfYear, localSolarHour: h, latitudeDeg: latitudeDeg)
            return min(1.0, max(0.0, a / maxAlt))
        }

        return Ag47SolarReading(
            date: date,
            solarAltitudeDeg: altNow,
            shadowRatio: shadowRatio,
            windowKind: window,
            recommendedStock: stock,
            recommendedFilter: filter,
            normalizedDayProgress: progress,
            nextGoldenTimeText: nextTime,
            arcPoints: arcPoints
        )
    }

    static func solarAltitudeDegrees(dayOfYear: Double, localSolarHour: Double, latitudeDeg: Double) -> Double {
        let latRad = latitudeDeg * .pi / 180.0
        // Cooper solar declination approximation (degrees)
        let declDeg = 23.44 * sin((2.0 * .pi / 365.0) * (dayOfYear - 81.0))
        let declRad = declDeg * .pi / 180.0
        let hourAngleRad = (localSolarHour - 12.0) * 15.0 * .pi / 180.0
        let sinAlt = sin(latRad) * sin(declRad) + cos(latRad) * cos(declRad) * cos(hourAngleRad)
        let clamped = min(1.0, max(-1.0, sinAlt))
        return asin(clamped) * 180.0 / .pi
    }
}
