import Foundation
import StoreKit

/// Manages the clean, subscription-free one-time Darkroom unlock via StoreKit 2.
/// Camera shooting + all 6 built-in B&W stocks + optical filters are 100% FREE forever.
/// Standalone Darkroom allows 3 free full trial prints; 4th print or saving custom recipes
/// triggers the single one-time unlock (no subscription, no dark patterns).
@MainActor
final class StoreManager: ObservableObject {
    /// Temporarily false during active feature & sensitometry tuning so all Darkroom tools are open.
    /// Flip back to `true` before App Store release to enable 3-print trial + one-time StoreKit 2 unlock.
    static let paywallEnabled = false
    static let darkroomProProductId = "com.plata.darkroom.pro"
    static let freeDarkroomTrialLimit = 3

    @Published private(set) var isDarkroomUnlocked: Bool = !StoreManager.paywallEnabled
    @Published private(set) var product: Product?
    @Published private(set) var freePrintsUsed: Int = 0
    @Published var isPurchasing: Bool = false
    @Published var errorMessage: String?

    private let printsUsedKey = "plata_free_darkroom_prints_used_v1"
    private var updatesTask: Task<Void, Never>?

    var remainingFreePrints: Int {
        max(0, Self.freeDarkroomTrialLimit - freePrintsUsed)
    }

    var canExportFromDarkroom: Bool {
        !Self.paywallEnabled || isDarkroomUnlocked || remainingFreePrints > 0
    }

    init() {
        freePrintsUsed = UserDefaults.standard.integer(forKey: printsUsedKey)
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
        guard Self.paywallEnabled, !isDarkroomUnlocked else { return }
        freePrintsUsed += 1
        UserDefaults.standard.set(freePrintsUsed, forKey: printsUsedKey)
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
