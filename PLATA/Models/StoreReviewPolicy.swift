import Foundation

/// Natural achievement milestones where Ag47 may quietly invoke Apple's native StoreKit review prompt.
/// Zero pre-screening dialogs (strictly compliant with App Store Review Guidelines 1.1.7 / 3.2.2).
public enum StoreReviewMilestone: String, Codable, Equatable, Sendable {
    /// Successfully rendered and saved a finished monochrome darkroom or gallery print to Photos.
    case printExported
    /// Developed a real SuperSnap blind roll and revealed the 35mm contact sheet.
    case superSnapRollDeveloped
    /// Saved a custom darkroom toning card recipe.
    case customRecipeSaved
    /// User completed standard camera or QuickSnap captures and later returned to an idle editor.
    case cameraCaptureReviewed
}

/// Strictly on-device, zero-PII local counters stored in `UserDefaults` (compatible with `CA92.1`).
/// Never stores filenames, photo content, account identifiers, or network state.
public struct StoreReviewHistory: Codable, Equatable, Sendable {
    public var activeDayKeys: Set<String> = []
    public var savedPrintCount: Int = 0
    public var completedExportCount: Int = 0
    public var developedRollCount: Int = 0
    public var savedRecipeCount: Int = 0
    public var capturedPhotoCount: Int = 0
    public var lastPromptedVersion: String? = nil
    public var lastPromptedAt: Date? = nil

    public init(
        activeDayKeys: Set<String> = [],
        savedPrintCount: Int = 0,
        completedExportCount: Int = 0,
        developedRollCount: Int = 0,
        savedRecipeCount: Int = 0,
        capturedPhotoCount: Int = 0,
        lastPromptedVersion: String? = nil,
        lastPromptedAt: Date? = nil
    ) {
        self.activeDayKeys = activeDayKeys
        self.savedPrintCount = savedPrintCount
        self.completedExportCount = completedExportCount
        self.developedRollCount = developedRollCount
        self.savedRecipeCount = savedRecipeCount
        self.capturedPhotoCount = capturedPhotoCount
        self.lastPromptedVersion = lastPromptedVersion
        self.lastPromptedAt = lastPromptedAt
    }

    private enum CodingKeys: String, CodingKey {
        case activeDayKeys
        case savedPrintCount
        case completedExportCount
        case developedRollCount
        case savedRecipeCount
        case capturedPhotoCount
        case lastPromptedVersion
        case lastPromptedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.activeDayKeys = try c.decodeIfPresent(Set<String>.self, forKey: .activeDayKeys) ?? []
        self.savedPrintCount = try c.decodeIfPresent(Int.self, forKey: .savedPrintCount) ?? 0
        self.completedExportCount = try c.decodeIfPresent(Int.self, forKey: .completedExportCount) ?? 0
        self.developedRollCount = try c.decodeIfPresent(Int.self, forKey: .developedRollCount) ?? 0
        self.savedRecipeCount = try c.decodeIfPresent(Int.self, forKey: .savedRecipeCount) ?? 0
        self.capturedPhotoCount = try c.decodeIfPresent(Int.self, forKey: .capturedPhotoCount) ?? 0
        self.lastPromptedVersion = try c.decodeIfPresent(String.self, forKey: .lastPromptedVersion)
        self.lastPromptedAt = try c.decodeIfPresent(Date.self, forKey: .lastPromptedAt)
    }

    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    public mutating func recordActiveDay(at date: Date = Date(), calendar: Calendar = .current) {
        activeDayKeys.insert(Self.dayKey(for: date, calendar: calendar))
        if activeDayKeys.count > 120 {
            activeDayKeys = Set(activeDayKeys.sorted().suffix(60))
        }
    }

    public mutating func recordPrompted(appVersion: String, at date: Date = Date()) {
        let trimmed = appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            lastPromptedVersion = trimmed
        }
        lastPromptedAt = date
    }
}

/// Pure Foundation policy engine for StoreKit in-app review gating (100% offline unit-testable).
public enum StoreReviewPolicy {
    public static let appStoreID = "6843315705"
    public static let writeReviewURLString = "https://apps.apple.com/app/id6843315705?action=write-review"
    public static let supportURLString = "https://ag47.foxlaoy.com/support"

    public static let minimumActiveDays = 3
    public static let minimumSavedPrints = 3
    public static let minimumCooldownDays = 90
    public static let settleDelayNanoseconds: UInt64 = 700_000_000 // 700ms settle guard before live idle re-check

    public static var writeReviewURL: URL? {
        URL(string: writeReviewURLString)
    }

    public static var supportURL: URL? {
        URL(string: supportURLString)
    }

    /// Gate 1: User has genuinely experienced Ag47 (>= 3 distinct active days OR >= 3 saved prints).
    public static func hasReachedEngagementThreshold(_ history: StoreReviewHistory) -> Bool {
        history.activeDayKeys.count >= minimumActiveDays
            || history.savedPrintCount >= minimumSavedPrints
    }

    /// Evaluates all 5 mandatory compliance & restraint gates:
    /// 1) Real-time idle guard (not busy, keyboard dismissed)
    /// 2) Engagement threshold (>= 3 active days or >= 3 saved prints)
    /// 3) Genuine achievement milestone completed (>= 1)
    /// 4) Single-version dedup (at most once per `CFBundleShortVersionString`)
    /// 5) Cross-version 90-day cooldown
    public static func shouldRequestReview(
        for milestone: StoreReviewMilestone,
        history: StoreReviewHistory,
        appVersion: String,
        now: Date = Date(),
        isBusy: Bool = false,
        isKeyboardVisible: Bool = false
    ) -> Bool {
        guard !isBusy, !isKeyboardVisible else { return false }

        let version = appVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !version.isEmpty, hasReachedEngagementThreshold(history) else { return false }

        switch milestone {
        case .printExported:
            guard history.completedExportCount >= 1 else { return false }
        case .superSnapRollDeveloped:
            guard history.developedRollCount >= 1 else { return false }
        case .customRecipeSaved:
            guard history.savedRecipeCount >= 1 else { return false }
        case .cameraCaptureReviewed:
            guard history.capturedPhotoCount >= 1 else { return false }
        }

        if history.lastPromptedVersion == version {
            return false
        }

        if let last = history.lastPromptedAt,
           now.timeIntervalSince(last) < TimeInterval(minimumCooldownDays) * 86_400 {
            return false
        }

        return true
    }
}
