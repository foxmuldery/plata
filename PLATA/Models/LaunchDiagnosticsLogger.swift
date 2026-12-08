import Foundation
import Metal
import os

enum DiagnosticLevel: String, Codable, CaseIterable, Sendable {
    case debug   = "DEBUG"
    case info    = "INFO"
    case warning = "WARN"
    case error   = "ERROR"

    var paddedTag: String {
        switch self {
        case .debug:   return "DEBUG"
        case .info:    return "INFO "
        case .warning: return "WARN "
        case .error:   return "ERROR"
        }
    }
}

struct DiagnosticEvent: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let timestamp: Date
    let elapsedMs: Int
    let category: String
    let level: DiagnosticLevel
    let message: String

    init(
        id: UUID = UUID(),
        timestamp: Date,
        elapsedMs: Int,
        category: String,
        level: DiagnosticLevel,
        message: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.elapsedMs = elapsedMs
        self.category = category
        self.level = level
        self.message = message
    }
}

struct LaunchSessionRecord: Codable, Identifiable, Equatable, Sendable {
    let id: String
    let startedAt: Date
    let appVersion: String
    let buildNumber: String
    let iosVersion: String
    let deviceModel: String
    var metalDeviceName: String
    var events: [DiagnosticEvent]

    var errorCount: Int {
        events.reduce(into: 0) { count, event in
            if event.level == .error { count += 1 }
        }
    }

    var warningCount: Int {
        events.reduce(into: 0) { count, event in
            if event.level == .warning { count += 1 }
        }
    }
}

/// Thread-safe persistent launch diagnostics recorder.
/// Stores structured JSON session logs under Application Support/PLATA/launch-sessions/
/// and enforces strict 10-launch retention with one-tap UTF-8 report export.
final class LaunchDiagnosticsLogger: @unchecked Sendable {
    static let shared = LaunchDiagnosticsLogger()
    static let cloudIngestURL = URL(string: "https://plata-diag.foxlaoy.com/v1/report")!

    private static let autoUploadDefaultsKey = "plata_auto_upload_diag_v1"
    private static let lastAutoUploadedSessionDefaultsKey = "plata_last_auto_uploaded_session_v1"

    enum DiagnosticUploadError: LocalizedError, Sendable {
        case emptyReport
        case httpStatus(Int)
        case invalidResponse

        var errorDescription: String? {
            switch self {
            case .emptyReport: return "Diagnostic report is empty"
            case .httpStatus(let code): return "HTTP \(code)"
            case .invalidResponse: return "Invalid server response"
            }
        }
    }

    struct StructuredDiagnosticEvent: Encodable, Equatable, Sendable {
        let category: String
        let level: String
        let count: Int
    }

    struct CloudDiagnosticPayload: Encodable, Equatable, Sendable {
        let platform: String
        let appVersion: String
        let buildNumber: String
        let deviceModel: String
        let osVersion: String
        let gpuName: String
        let triggerKind: String
        let launchCount: Int
        let warningsCount: Int
        let errorsCount: Int
        let structuredEvents: [StructuredDiagnosticEvent]
    }

    private struct CloudUploadResponse: Decodable {
        let ok: Bool
        let reportId: String?
    }

    /// Opt-in automatic upload of previous session logs when warnings/errors occurred.
    /// Defaults to `false` for App Store privacy compliance (0 photos, 0 GPS, 0 identity).
    var autoUploadErrorsEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: Self.autoUploadDefaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoUploadDefaultsKey) }
    }

    let maxSessions: Int

    private let maxEventsPerSession = 2000
    private let storageDirectory: URL
    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.plata.diagnostics.io", qos: .utility)
    private let osLogger = Logger(subsystem: "com.plata.darkroom", category: "Diagnostics")

    private var currentSession: LaunchSessionRecord?
    private var currentFileName: String?
    private var launchMonotonicStart: CFAbsoluteTime = 0

    convenience init() {
        let baseDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let sessionsDir = baseDir
            .appendingPathComponent("PLATA", isDirectory: true)
            .appendingPathComponent("launch-sessions", isDirectory: true)
        self.init(storageDirectory: sessionsDir, maxSessions: 10)
    }

    init(storageDirectory: URL, maxSessions: Int = 10) {
        self.storageDirectory = storageDirectory
        self.maxSessions = max(1, maxSessions)
    }

    // MARK: - Static Environment Metadata (Nonisolated / Swift 6 Safe)

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    static var iosVersion: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        if v.patchVersion > 0 {
            return "iOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        }
        return "iOS \(v.majorVersion).\(v.minorVersion)"
    }

    static var deviceModel: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let identifier = mirror.children.reduce(into: "") { acc, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            acc.append(Character(UnicodeScalar(UInt8(value))))
        }
        return identifier.isEmpty ? "Unknown" : identifier
    }

    static var defaultMetalDeviceName: String {
        MTLCreateSystemDefaultDevice()?.name ?? "Unavailable"
    }

    // MARK: - Public API

    /// Starts the launch session for the current process. Idempotent per instance.
    func startNewLaunchSession(metalDeviceName: String? = nil) {
        var snapshotToPersist: (LaunchSessionRecord, String)?

        lock.lock()
        if var existing = currentSession, let fileName = currentFileName {
            if let supplied = metalDeviceName?.trimmingCharacters(in: .whitespacesAndNewlines),
               !supplied.isEmpty,
               existing.metalDeviceName != supplied {
                existing.metalDeviceName = supplied
                currentSession = existing
                snapshotToPersist = (existing, fileName)
            }
            lock.unlock()
            if let (record, name) = snapshotToPersist {
                enqueuePersist(record: record, fileName: name)
            }
            return
        }

        let created = createSessionLocked(metalDeviceName: metalDeviceName, startedAt: Date())
        lock.unlock()

        osLogger.info("Launch session started [\(created.0.id, privacy: .public)] GPU=\(created.0.metalDeviceName, privacy: .public)")
        enqueuePersist(record: created.0, fileName: created.1)
    }

    /// Appends a timestamped event to the active launch session and schedules background persistence.
    func log(category: String, level: DiagnosticLevel = .info, _ message: String) {
        let now = Date()
        let monotonicNow = CFAbsoluteTimeGetCurrent()

        lock.lock()
        if currentSession == nil {
            _ = createSessionLocked(metalDeviceName: nil, startedAt: now)
        }
        let elapsedMs = max(0, Int(((monotonicNow - launchMonotonicStart) * 1000.0).rounded()))
        let event = DiagnosticEvent(
            timestamp: now,
            elapsedMs: elapsedMs,
            category: category,
            level: level,
            message: message
        )
        currentSession?.events.append(event)
        if let count = currentSession?.events.count, count > maxEventsPerSession, var session = currentSession {
            let head = Array(session.events.prefix(100))
            let tail = Array(session.events.suffix(maxEventsPerSession - 100))
            session.events = head + tail
            currentSession = session
        }
        let snapshot = currentSession
        let fileName = currentFileName
        lock.unlock()

        switch level {
        case .debug:
            osLogger.debug("[\(category, privacy: .public)] \(message, privacy: .public)")
        case .info:
            osLogger.info("[\(category, privacy: .public)] \(message, privacy: .public)")
        case .warning:
            osLogger.warning("[\(category, privacy: .public)] \(message, privacy: .public)")
        case .error:
            osLogger.error("[\(category, privacy: .public)] \(message, privacy: .public)")
        }

        if let snapshot, let fileName {
            enqueuePersist(record: snapshot, fileName: fileName)
        }
    }

    /// Returns the active launch session's identifier, if started.
    func activeSessionId() -> String? {
        lock.lock()
        let id = currentSession?.id
        lock.unlock()
        return id
    }

    /// Returns up to `maxSessions` (10) launch sessions ordered newest first.
    func recentSessions() -> [LaunchSessionRecord] {
        let inMemory: LaunchSessionRecord? = {
            lock.lock()
            let session = currentSession
            lock.unlock()
            return session
        }()

        let diskRecords: [LaunchSessionRecord] = ioQueue.sync {
            loadDiskRecordsOnIOQueue()
        }

        var byId: [String: LaunchSessionRecord] = [:]
        for record in diskRecords {
            byId[record.id] = record
        }
        if let inMemory {
            byId[inMemory.id] = inMemory
        }

        let sorted = byId.values.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt {
                return lhs.startedAt > rhs.startedAt
            }
            return lhs.id > rhs.id
        }
        return Array(sorted.prefix(maxSessions))
    }

    /// Exports a human-readable UTF-8 diagnostic report covering up to the latest 10 launches.
    func exportLastTenLaunchesFile() throws -> URL {
        let sessions = recentSessions()
        let report = buildTextReport(sessions: sessions, generatedAt: Date())

        let fileStamp = Self.filenameTimestamp(Date())
        let fileName = "Ag47_Diagnostics_Last10Launches_\(fileStamp).txt"
        let exportURL = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)

        guard let data = report.data(using: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        try data.write(to: exportURL, options: .atomic)
        return exportURL
    }

    private static let allowedCloudCategories: Set<String> = [
        "Camera", "Darkroom", "PrintRoom", "Export", "Storage", "Updater",
        "Audio", "Permissions", "Lifecycle", "Optical", "SuperSnap", "Other"
    ]

    static func canonicalCloudCategory(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if allowedCloudCategories.contains(trimmed) {
            return trimmed
        }
        switch trimmed.lowercased() {
        case "negativevault", "storage": return "Storage"
        case "recipe", "darkroom": return "Darkroom"
        case "printroom": return "PrintRoom"
        case "camera", "camera2": return "Camera"
        case "export": return "Export"
        case "updater", "ota": return "Updater"
        case "audio", "haptics": return "Audio"
        case "permissions": return "Permissions"
        case "optical", "metal", "gl": return "Optical"
        case "supersnap": return "SuperSnap"
        case "lifecycle", "app", "system", "diagnostics", "crash", "navigation", "settings", "ui":
            return "Lifecycle"
        default:
            return "Other"
        }
    }

    /// Builds the strictly structured cloud upload payload (zero free-form text, zero user notes, zero UUIDs/paths).
    func buildCloudPayload(triggerKind: String = "manual") -> CloudDiagnosticPayload {
        let sessions = recentSessions()
        let totalWarnings = sessions.reduce(0) { $0 + $1.warningCount }
        let totalErrors = sessions.reduce(0) { $0 + $1.errorCount }
        let normalizedTrigger = (triggerKind == "auto_prev_session") ? "auto_prev_session" : "manual"

        var bucketCounts: [String: (cat: String, lvl: String, count: Int)] = [:]
        for session in sessions {
            for ev in session.events {
                let safeCat = Self.canonicalCloudCategory(ev.category)
                let safeLvl: String = {
                    switch ev.level {
                    case .info, .debug: return "INFO"
                    case .warning: return "WARN"
                    case .error: return "ERROR"
                    }
                }()
                let key = "\(safeCat)|\(safeLvl)"
                if let existing = bucketCounts[key] {
                    bucketCounts[key] = (existing.cat, existing.lvl, existing.count + 1)
                } else {
                    bucketCounts[key] = (safeCat, safeLvl, 1)
                }
            }
        }
        let structured = bucketCounts.values
            .sorted { ($0.cat, $0.lvl) < ($1.cat, $1.lvl) }
            .prefix(64)
            .map { StructuredDiagnosticEvent(category: $0.cat, level: $0.lvl, count: $0.count) }

        let v = ProcessInfo.processInfo.operatingSystemVersion
        let osMajorOnly = "iOS \(v.majorVersion)"

        return CloudDiagnosticPayload(
            platform: "iOS",
            appVersion: Self.appVersion,
            buildNumber: Self.buildNumber,
            deviceModel: Self.deviceModel,
            osVersion: osMajorOnly,
            gpuName: sessions.first?.metalDeviceName ?? Self.defaultMetalDeviceName,
            triggerKind: normalizedTrigger,
            launchCount: sessions.count,
            warningsCount: totalWarnings,
            errorsCount: totalErrors,
            structuredEvents: Array(structured)
        )
    }

    /// Uploads strictly structured anonymous diagnostic counts to Ag47's Cloudflare collector.
    /// Uses an ephemeral URLSession (zero cookies/cache/tracking) and returns the short report ID.
    func uploadLastTenLaunchesReport(
        triggerKind: String = "manual"
    ) async throws -> String {
        let payload = buildCloudPayload(triggerKind: triggerKind)
        guard payload.launchCount > 0 else {
            throw DiagnosticUploadError.emptyReport
        }

        let bodyData = try JSONEncoder().encode(payload)
        var request = URLRequest(url: Self.cloudIngestURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = bodyData

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 15
        config.httpCookieStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DiagnosticUploadError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw DiagnosticUploadError.httpStatus(http.statusCode)
        }
        let decoded = try JSONDecoder().decode(CloudUploadResponse.self, from: data)
        guard decoded.ok, let reportId = decoded.reportId, !reportId.isEmpty else {
            throw DiagnosticUploadError.invalidResponse
        }

        log(
            category: "Diagnostics",
            level: .info,
            "Uploaded anonymous report #\(reportId) (trigger=\(payload.triggerKind), W=\(payload.warningsCount), E=\(payload.errorsCount))"
        )
        return reportId
    }

    /// If the user explicitly opted in (`autoUploadErrorsEnabled == true`), checks whether the most
    /// recent completed session recorded any warnings or errors and silently uploads it once.
    func autoUploadPreviousSessionIfNeeded() async {
        guard autoUploadErrorsEnabled else { return }
        let currentId = activeSessionId()
        let sessions = recentSessions()
        guard let previous = sessions.first(where: { $0.id != currentId }) else { return }
        guard previous.warningCount > 0 || previous.errorCount > 0 else { return }

        let lastUploaded = UserDefaults.standard.string(forKey: Self.lastAutoUploadedSessionDefaultsKey)
        guard lastUploaded != previous.id else { return }

        do {
            _ = try await uploadLastTenLaunchesReport(triggerKind: "auto_prev_session")
            UserDefaults.standard.set(previous.id, forKey: Self.lastAutoUploadedSessionDefaultsKey)
        } catch {
            log(
                category: "Diagnostics",
                level: .debug,
                "Auto-upload skipped (network unavailable: \(error.localizedDescription))"
            )
        }
    }

    // MARK: - Internal Helpers

    private func createSessionLocked(
        metalDeviceName: String?,
        startedAt: Date
    ) -> (LaunchSessionRecord, String) {
        let resolvedMetal: String
        if let supplied = metalDeviceName?.trimmingCharacters(in: .whitespacesAndNewlines), !supplied.isEmpty {
            resolvedMetal = supplied
        } else {
            resolvedMetal = Self.defaultMetalDeviceName
        }

        let sessionId = UUID().uuidString
        let appVer = Self.appVersion
        let buildNum = Self.buildNumber
        let osVer = Self.iosVersion
        let model = Self.deviceModel

        let bootEvent = DiagnosticEvent(
            timestamp: startedAt,
            elapsedMs: 0,
            category: "Lifecycle",
            level: .info,
            message: "Launch session started (v\(appVer) build \(buildNum), \(model), \(osVer), GPU: \(resolvedMetal))"
        )

        let record = LaunchSessionRecord(
            id: sessionId,
            startedAt: startedAt,
            appVersion: appVer,
            buildNumber: buildNum,
            iosVersion: osVer,
            deviceModel: model,
            metalDeviceName: resolvedMetal,
            events: [bootEvent]
        )

        let micros = UInt64(max(0, startedAt.timeIntervalSince1970) * 1_000_000.0)
        let shortId = String(sessionId.prefix(8))
        let fileName = String(format: "launch_%020llu_%@.json", micros, shortId)

        self.currentSession = record
        self.currentFileName = fileName
        self.launchMonotonicStart = CFAbsoluteTimeGetCurrent()

        return (record, fileName)
    }

    private func enqueuePersist(record: LaunchSessionRecord, fileName: String) {
        ioQueue.async { [weak self] in
            self?.persistAndPruneOnIOQueue(record: record, fileName: fileName)
        }
    }

    private func persistAndPruneOnIOQueue(record: LaunchSessionRecord, fileName: String) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            let encoder = Self.makeJSONEncoder()
            let data = try encoder.encode(record)
            let targetURL = storageDirectory.appendingPathComponent(fileName)
            try data.write(to: targetURL, options: .atomic)
            pruneOverflowFilesOnIOQueue()
        } catch {
            osLogger.error("Failed to persist launch session: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func pruneOverflowFilesOnIOQueue() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: storageDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let jsonFiles = urls.filter { $0.pathExtension.lowercased() == "json" }
        guard jsonFiles.count > maxSessions else { return }

        let decoder = Self.makeJSONDecoder()
        let ranked: [(url: URL, startedAt: Date, name: String)] = jsonFiles.map { url in
            if let data = try? Data(contentsOf: url),
               let record = try? decoder.decode(LaunchSessionRecord.self, from: data) {
                return (url, record.startedAt, url.lastPathComponent)
            }
            let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return (url, modDate, url.lastPathComponent)
        }.sorted { lhs, rhs in
            if lhs.startedAt != rhs.startedAt {
                return lhs.startedAt > rhs.startedAt
            }
            return lhs.name > rhs.name
        }

        for obsolete in ranked.dropFirst(maxSessions) {
            try? fm.removeItem(at: obsolete.url)
        }
    }

    private func loadDiskRecordsOnIOQueue() -> [LaunchSessionRecord] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: storageDirectory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let decoder = Self.makeJSONDecoder()
        var records: [LaunchSessionRecord] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            if let data = try? Data(contentsOf: url),
               let record = try? decoder.decode(LaunchSessionRecord.self, from: data) {
                records.append(record)
            }
        }
        return records
    }

    // MARK: - Formatting & Serialization

    private static func scrubDiagnosticText(_ input: String) -> String {
        var text = input
        // Redact UUIDs, absolute user/container paths, and email-like tokens
        let patterns = [
            "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}",
            "/var/mobile/Containers/[^\\s,);]+",
            "/Users/[^\\s,);]+",
            "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "<redacted>")
            }
        }
        return text
    }

    private func buildTextReport(
        sessions: [LaunchSessionRecord],
        generatedAt: Date,
        redactIdentifiers: Bool = false
    ) -> String {
        var lines: [String] = []
        lines.reserveCapacity(128)

        let totalEvents = sessions.reduce(0) { $0 + $1.events.count }
        let totalWarnings = sessions.reduce(0) { $0 + $1.warningCount }
        let totalErrors = sessions.reduce(0) { $0 + $1.errorCount }
        let activeId = activeSessionId()

        lines.append("========================================================================")
        lines.append("Ag47 — DIAGNOSTIC LAUNCH REPORT (LAST \(maxSessions) LAUNCHES)")
        lines.append("========================================================================")
        lines.append("Generated (UTC)   : \(redactIdentifiers ? String(Self.iso8601String(generatedAt).prefix(13)) + ":00Z" : Self.iso8601String(generatedAt))")
        if !redactIdentifiers {
            lines.append("Generated (Local) : \(Self.localTimestampString(generatedAt))")
        }
        lines.append("App Version       : v\(Self.appVersion) (Build \(Self.buildNumber))")
        lines.append("OS Version        : \(redactIdentifiers ? Self.iosVersion : "\(Self.iosVersion) (\(ProcessInfo.processInfo.operatingSystemVersionString))")")
        lines.append("Device Identifier : \(Self.deviceModel)")
        lines.append("Metal GPU         : \(sessions.first?.metalDeviceName ?? Self.defaultMetalDeviceName)")
        lines.append("Sessions Included : \(sessions.count) / \(maxSessions)")
        lines.append("Total Events      : \(totalEvents)  |  Warnings: \(totalWarnings)  |  Errors: \(totalErrors)")
        lines.append("")

        // Consolidated Error & Warning Summary
        lines.append("------------------------------------------------------------------------")
        lines.append("ERROR & WARNING SUMMARY")
        lines.append("------------------------------------------------------------------------")
        var issueLines: [String] = []
        for (idx, session) in sessions.enumerated() {
            let label = String(format: "#%02d", idx + 1)
            for event in session.events where event.level == .error || event.level == .warning {
                let offset = String(format: "+%06d ms", event.elapsedMs)
                let msg = redactIdentifiers ? Self.scrubDiagnosticText(event.message) : event.message
                issueLines.append("[\(label)] [\(offset)] [\(event.level.paddedTag)] [\(event.category)] \(msg)")
            }
        }
        if issueLines.isEmpty {
            lines.append("No warnings or errors recorded across the recent \(sessions.count) launch session(s).")
        } else {
            lines.append(contentsOf: issueLines)
        }
        lines.append("")

        // Detailed Sessions (Reverse Chronological)
        if sessions.isEmpty {
            lines.append("No launch sessions recorded yet.")
        } else {
            for (idx, session) in sessions.enumerated() {
                let rank = String(format: "#%02d", idx + 1)
                let liveTag = (session.id == activeId) ? " [CURRENT SESSION]" : ""
                lines.append("========================================================================")
                lines.append("SESSION \(rank)\(liveTag)")
                lines.append("------------------------------------------------------------------------")
                if !redactIdentifiers {
                    lines.append("Session ID   : \(session.id)")
                    lines.append("Started At   : \(Self.localTimestampString(session.startedAt)) (\(Self.iso8601String(session.startedAt)))")
                } else {
                    lines.append("Started (UTC): \(String(Self.iso8601String(session.startedAt).prefix(13))):00Z")
                }
                lines.append("Version      : v\(session.appVersion) (Build \(session.buildNumber))")
                lines.append("Environment  : \(session.deviceModel) | \(session.iosVersion) | GPU: \(session.metalDeviceName)")
                lines.append("Counts       : \(session.events.count) event(s), \(session.warningCount) warning(s), \(session.errorCount) error(s)")
                lines.append("------------------------------------------------------------------------")

                if session.events.isEmpty {
                    lines.append("  (No events recorded)")
                } else {
                    for event in session.events {
                        let offset = String(format: "+%06d ms", event.elapsedMs)
                        let msg = redactIdentifiers ? Self.scrubDiagnosticText(event.message) : event.message
                        if redactIdentifiers {
                            lines.append("  [\(offset)] [\(event.level.paddedTag)] [\(event.category)] \(msg)")
                        } else {
                            let ts = Self.iso8601String(event.timestamp)
                            lines.append("  [\(offset)] [\(ts)] [\(event.level.paddedTag)] [\(event.category)] \(msg)")
                        }
                    }
                }
                lines.append("")
            }
        }

        lines.append("========================================================================")
        lines.append("END OF Ag47 DIAGNOSTIC REPORT")
        lines.append("========================================================================")
        return lines.joined(separator: "\n") + "\n"
    }

    private static func makeJSONEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(iso8601String(date))
        }
        return encoder
    }

    private static func makeJSONDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let fractionalStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
            if let parsed = try? fractionalStyle.parse(raw) {
                return parsed
            }
            let standardStyle = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
            if let parsed = try? standardStyle.parse(raw) {
                return parsed
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(raw)")
        }
        return decoder
    }

    private static func iso8601String(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    private static func localTimestampString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS ZZZZ"
        return formatter.string(from: date)
    }

    private static func filenameTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        return formatter.string(from: date)
    }
}
