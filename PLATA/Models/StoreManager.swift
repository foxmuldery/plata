import Foundation
import StoreKit

/// Manages the clean, subscription-free one-time Ag47 PRO unlock via StoreKit 2.
/// Commercial release tier (when `paywallEnabled = true`):
/// - Free forever: 3 core silver-gelatin emulsions (MONO 125, HI-CON 400, STREET 400),
///   UV baseline + 3 classic optical filters (Y2, O2, G11), unlimited watermark-free camera shooting,
///   live viewfinder preview of all 8 emulsions & 6 filters, and 5 complimentary darkroom trial prints.
/// - Ag47 PRO (one-time buyout, zero subscription, Family Sharing OFF): unlocks the 5 PRO silver-gelatin
///   emulsions (INSTANT 640, FROST 100, CINE 250, GRIT 3200, INFRA 400), 3 specialty optical glass filters
///   (R25, BM, ST), unlimited darkroom & gallery Print Room mounting, and unlimited custom recipes + QR cards.
@MainActor
final class StoreManager: ObservableObject {
    /// Kept `false` during active TestFlight beta so testers enjoy 100% of features unlocked.
    /// Flip to `true` before App Store launch to activate the 3-Free / 5-PRO / UV+3-Free-Filters / 5-Trial-Prints buyout funnel.
    static let paywallEnabled = false
    static let darkroomProProductId = "com.plata.darkroom.pro"
    static let freeDarkroomTrialLimit = 5
    static let freeBuiltInStockIds: Set<String> = ["mono_m", "street_400", "street_hc"]
    static let freeOpticalFilters: Set<OpticalColorFilter> = [.off, .y2, .o2, .g11]

    @Published private(set) var isDarkroomUnlocked: Bool = !StoreManager.paywallEnabled
    @Published private(set) var product: Product?
    @Published private(set) var freePrintsUsed: Int = 0
    @Published private(set) var totalSuccessfulPrints: Int = 0
    @Published var isPurchasing: Bool = false
    @Published var errorMessage: String?

    private let printsUsedKey = "plata_free_darkroom_prints_used_v1"
    private let totalPrintsKey = "plata_total_darkroom_prints_v1"
    private let lastReviewVersionKey = "plata_last_review_prompt_version_v1"
    private var updatesTask: Task<Void, Never>?

    var remainingFreePrints: Int {
        max(0, Self.freeDarkroomTrialLimit - freePrintsUsed)
    }

    var canExportFromDarkroom: Bool {
        !Self.paywallEnabled || isDarkroomUnlocked || remainingFreePrints > 0
    }

    func isStockUnlocked(_ stockId: String) -> Bool {
        !Self.paywallEnabled || isDarkroomUnlocked || Self.freeBuiltInStockIds.contains(stockId)
    }

    func isFilterUnlocked(_ filter: OpticalColorFilter) -> Bool {
        !Self.paywallEnabled || isDarkroomUnlocked || Self.freeOpticalFilters.contains(filter)
    }

    init() {
        freePrintsUsed = UserDefaults.standard.integer(forKey: printsUsedKey)
        totalSuccessfulPrints = UserDefaults.standard.integer(forKey: totalPrintsKey)
        if !Self.paywallEnabled {
            isDarkroomUnlocked = true
            return
        }
        updatesTask = listenForTransactions()
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func recordDarkroomPrintUsed() {
        totalSuccessfulPrints += 1
        UserDefaults.standard.set(totalSuccessfulPrints, forKey: totalPrintsKey)
        if Self.paywallEnabled, !isDarkroomUnlocked {
            freePrintsUsed += 1
            UserDefaults.standard.set(freePrintsUsed, forKey: printsUsedKey)
        }
    }

    /// Pure gentle review gate: only fires once per version after the user has completed
    /// at least 3 darkroom prints (or saved a custom recipe after at least 1 print).
    /// Never fires on launch, camera cold start, or paywall sheets.
    func shouldRequestGentleReview(isCustomRecipeSave: Bool = false) -> Bool {
        let currentVersion = LaunchDiagnosticsLogger.appVersion
        if UserDefaults.standard.string(forKey: lastReviewVersionKey) == currentVersion {
            return false
        }
        if isCustomRecipeSave {
            return totalSuccessfulPrints >= 1
        }
        return totalSuccessfulPrints >= 3
    }

    func markGentleReviewRequested() {
        UserDefaults.standard.set(LaunchDiagnosticsLogger.appVersion, forKey: lastReviewVersionKey)
    }

    func loadProducts() async {
        do {
            let fetched = try await Product.products(for: [Self.darkroomProProductId])
            product = fetched.first
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func purchaseDarkroomPro() async -> Bool {
        guard let product else {
            errorMessage = "商品信息加载中，请稍后重试。"
            return false
        }
        isPurchasing = true
        errorMessage = nil
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let transaction = try checkVerified(verification)
                await transaction.finish()
                await refreshEntitlements()
                return isDarkroomUnlocked
            case .userCancelled, .pending:
                return false
            @unknown default:
                return false
            }
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func restorePurchases() async {
        do {
            try await AppStore.sync()
            await refreshEntitlements()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshEntitlements() async {
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            if let tx = try? checkVerified(result),
               tx.productID == Self.darkroomProProductId,
               tx.revocationDate == nil {
                unlocked = true
            }
        }
        isDarkroomUnlocked = unlocked
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task.detached { [weak self] in
            for await result in Transaction.updates {
                if let tx = try? result.payloadValue {
                    await tx.finish()
                    await self?.refreshEntitlements()
                }
            }
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw NSError(domain: "PLATA.Store", code: -1, userInfo: [NSLocalizedDescriptionKey: "购买凭据校验失败"])
        case .verified(let safe):
            return safe
        }
    }
}
