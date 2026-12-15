import Foundation

// MARK: - App Group Shared Container (Immutable Atomic JSON Mirror Only — Zero SQLite / 0xdead10cc Safe)

enum Ag47AppGroup {
    static let suiteId = "group.com.plata.darkroom"
    static let galleryWidgetKind = "com.plata.darkroom.widget.galleryFrame"

    static func containerURL(fileManager: FileManager = .default) -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: suiteId) {
            return groupURL
        }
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
        superSnapStockCode: "STREET 400"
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
    static let visibleItemLimit = 6

    var updatedAt: Date
    var items: [Ag47GalleryPrintItem]

    var visibleItems: [Ag47GalleryPrintItem] {
        Array(items.prefix(Self.visibleItemLimit))
    }

    static let empty = Ag47GalleryManifest(updatedAt: Date(), items: [])
}

struct Ag47WidgetInteractiveState: Codable, Equatable, Sendable {
    var currentPhotoIndex: Int
    var updatedAt: Date

    static let initial = Ag47WidgetInteractiveState(
        currentPhotoIndex: 0,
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
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            let key = item.name.lowercased()
            guard key == "memory" || key == "negid" else { continue }
            guard let value = item.value, !value.isEmpty, query[key] == nil else { return nil }
            query[key] = value
        }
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
