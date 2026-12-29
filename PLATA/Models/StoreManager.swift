import Foundation
import StoreKit

/// Trigger context for the context-aware Ag47 PRO one-time buyout sheet.
enum Ag47PaywallContext: Identifiable, Equatable {
    case general
    case proFilm(code: String)
    case proFilter(title: String)
    case proMount(name: String)
    case memorySlot(label: String)
    case recipeCard
    case brandStamp
    case darkroomPrints
    case customRecipe

    var id: String {
        switch self {
        case .general:              return "general"
        case .proFilm(let c):       return "film_\(c)"
        case .proFilter(let t):     return "filter_\(t)"
        case .proMount(let n):      return "mount_\(n)"
        case .memorySlot(let l):    return "mem_\(l)"
        case .recipeCard:           return "recipe_card"
        case .brandStamp:           return "brand_stamp"
        case .darkroomPrints:       return "darkroom_prints"
        case .customRecipe:         return "custom_recipe"
        }
    }

    var pillTag: String {
        switch self {
        case .general:              return PlataL10n.translate("Ag47+ · 一次永久买断")
        case .proFilm(let c):       return PlataL10n.translateFormat("正在试看 %@ · Ag+ 专属胶卷", c)
        case .proFilter(let t):     return PlataL10n.translateFormat("正在试看 %@ · Ag+ 特效滤镜", t)
        case .proMount(let n):      return PlataL10n.translateFormat("正在预览 %@ · Ag+ 画廊装裱", n)
        case .memorySlot(let l):    return PlataL10n.translateFormat("%@ · Ag+ 机身记忆档", l)
        case .recipeCard:           return PlataL10n.translate("Ag+ · 暗房配方分享卡")
        case .brandStamp:           return PlataL10n.translate("Ag+ · 隐藏边框 • Ag47 落款")
        case .darkroomPrints:       return PlataL10n.translate("免费试印已用完 · 无限暗房导出")
        case .customRecipe:         return PlataL10n.translate("Ag+ · 自定义调色配方")
        }
    }

    var headline: String {
        switch self {
        case .general:
            return PlataL10n.translate("一次买断 · 解锁全部胶卷、滤镜与暗房")
        case .proFilm(let c):
            return PlataL10n.translateFormat("解锁 %@ 与全部完整功能", c)
        case .proFilter(let t):
            return PlataL10n.translateFormat("解锁 %@ 与全部完整功能", t)
        case .proMount(let n):
            return PlataL10n.translateFormat("解锁「%@」与全部 7 款画廊装裱", n)
        case .memorySlot(let l):
            return PlataL10n.translateFormat("解锁 %@ 与完整 M1–M3 机身记忆档", l)
        case .recipeCard:
            return PlataL10n.translate("解锁暗房配方分享卡与 7 阶色卡")
        case .brandStamp:
            return PlataL10n.translate("解锁隐藏边框署名与自定义作者留言")
        case .darkroomPrints:
            return PlataL10n.translate("解除 5 张试印上限 · 无限暗房精修")
        case .customRecipe:
            return PlataL10n.translate("无限保存暗房专属调色配方")
        }
    }

    var exportButtonLabel: String {
        switch self {
        case .proFilm(let c):       return PlataL10n.translateFormat("解锁 %@ 并导出", c)
        case .proFilter(let t):     return PlataL10n.translateFormat("解锁 %@ 并导出", t)
        case .proMount(let n):      return PlataL10n.translateFormat("解锁「%@」并导出", n)
        case .brandStamp:           return PlataL10n.translate("解锁隐藏落款并导出")
        case .recipeCard:           return PlataL10n.translate("解锁配方卡并导出")
        case .darkroomPrints:       return PlataL10n.translate("试印用完 · 解锁无限冲印")
        default:                    return PlataL10n.translate("解锁 Ag47+ 并导出")
        }
    }
}

/// Manages the clean, subscription-free one-time Ag47 PRO unlock via StoreKit 2.
/// Complete 7-Point Ag47 PRO Entitlement Matrix (strictly zero subscription, Family Sharing OFF):
/// 1. Built-in Silver-Gelatin Films (8): 3 Free (`MONO 125`, `HI-CON 400`, `STREET 400`) + 5 PRO (`INSTANT 640`, `FROST 100`, `CINE 250`, `GRIT 3200`, `INFRA 400`) — live preview free for all 8.
/// 2. Optical Glass Filters (6 + UV): `UV + Y2 / O2 / G11` Free + `R25 / BM / ST` PRO — live preview free for all 6+UV.
/// 3. Museum Print Room Mounts (7): `满幅` (100% zero watermark) + `画廊白卡` Free + 5 PRO mounts — live preview free for all 7.
/// 4. Camera Memory Banks (M1–M3): `M1` Free + `M2 / M3` PRO.
/// 5. Shareable Recipe & Swatch Cards: Scanning/importing `Ag47-R1:` cards Free + generating/exporting dual-slide recipe & swatch cards PRO.
/// 6. Removable `• Ag47` Border Plaque: Full-bleed photos are ALWAYS watermark-free; hiding the `• Ag47` plaque on mounted borders is PRO.
/// 7. Mechanical Silver-Gelatin Darkroom & Custom Recipes: 5 complimentary full-feature trial prints Free + unlimited darkroom printing & unlimited Custom Recipes saved to camera wheel PRO.
@MainActor
final class StoreManager: ObservableObject {
    /// Production App Store 1.0 release switch (`true` enforces the 7-point Ag47+ one-time buyout via StoreKit 2).
    static let paywallEnabled = true
    static let darkroomProProductId = "com.plata.darkroom.ag47plus"
    static let freeDarkroomTrialLimit = 5
    static let freeBuiltInStockIds: Set<String> = ["mono_m", "street_400", "street_hc"]
    static let freeOpticalFilters: Set<OpticalColorFilter> = [.off, .y2, .o2, .g11]
    static let freeMatStyles: Set<PrintMatStyle> = [.fullBleed, .museumMat]

    /// Allows Director/QA during TestFlight beta (`paywallEnabled == false`) to toggle real Free-Tier mode
    /// in Settings to inspect every PRO micro-badge, live-preview gate, and context-aware Paywall sheet!
    @Published var simulateFreeTierPreview: Bool {
        didSet {
            defaults.set(simulateFreeTierPreview, forKey: simulateFreeTierKey)
        }
    }

    @Published private(set) var isDarkroomUnlocked: Bool = !StoreManager.paywallEnabled
    @Published private(set) var product: Product?
    @Published private(set) var freePrintsUsed: Int = 0
    @Published private(set) var totalSuccessfulPrints: Int = 0
    @Published var isPurchasing: Bool = false
    @Published var errorMessage: String?

    private let defaults: UserDefaults
    private let printsUsedKey = "plata_free_darkroom_prints_used_v1"
    private let totalPrintsKey = "plata_total_darkroom_prints_v1"
    private let simulateFreeTierKey = "ag47_simulate_free_tier_preview_v1"
    private var updatesTask: Task<Void, Never>?
    private var promotedIntentsTask: Task<Void, Never>?

    /// True when commercial gates are actively enforced (either production `paywallEnabled` OR QA simulation mode).
    var isPaywallEnforced: Bool {
        Self.paywallEnabled || simulateFreeTierPreview
    }

    /// Unified PRO access gate respecting both production StoreKit entitlements and beta Free-Tier preview mode.
    var hasProAccess: Bool {
        if simulateFreeTierPreview && !Self.paywallEnabled {
            return false
        }
        return !Self.paywallEnabled || isDarkroomUnlocked
    }

    var remainingFreePrints: Int {
        max(0, Self.freeDarkroomTrialLimit - freePrintsUsed)
    }

    // MARK: - 7-Point Ag47 PRO Entitlement Checks

    /// 1) Built-in silver-gelatin film emulsion check.
    func isStockUnlocked(_ stockId: String) -> Bool {
        hasProAccess || Self.freeBuiltInStockIds.contains(stockId)
    }

    /// 2) Physical optical glass filter check (`UV + Y2 / O2 / G11` free; `R25 / BM / ST` PRO).
    func isFilterUnlocked(_ filter: OpticalColorFilter) -> Bool {
        hasProAccess || Self.freeOpticalFilters.contains(filter)
    }

    /// 3) Exhibition Print Room mount check (`满幅` + `画廊白卡` free; remaining 5 gallery mounts PRO).
    func isMatStyleUnlocked(_ style: PrintMatStyle) -> Bool {
        hasProAccess || Self.freeMatStyles.contains(style)
    }

    /// 4) Camera body memory bank check (`M1` free; `M2 / M3` PRO).
    func isMemorySlotUnlocked(_ slotIndex: Int) -> Bool {
        hasProAccess || slotIndex <= 1
    }

    /// 5) Dual-slide shareable `Ag47-R1` recipe & 7-step tonal swatch card export (scanning/importing stays FREE).
    var canExportRecipeCard: Bool {
        hasProAccess
    }

    /// 6) Hiding the subtle `• Ag47` brand plaque on framed gallery borders (full-bleed photos are ALWAYS zero watermark).
    var canHideBrandStamp: Bool {
        hasProAccess
    }

    /// 7a) Mechanical Darkroom export check (5 complimentary full-feature trial prints, then PRO unlimited).
    var canExportFromDarkroom: Bool {
        hasProAccess || remainingFreePrints > 0
    }

    /// 7b) Saving unlimited Custom Recipes from Darkroom back to the camera dial.
    var canSaveCustomRecipe: Bool {
        hasProAccess
    }

    /// Returns the appropriate Paywall context if the user is currently previewing a PRO film or PRO filter in the live viewfinder.
    func lockedCameraComboContext(stock: FilmStock, filter: OpticalColorFilter) -> Ag47PaywallContext? {
        if !isStockUnlocked(stock.id) {
            return .proFilm(code: stock.code)
        }
        if !isFilterUnlocked(filter) {
            return .proFilter(title: filter.localizedTitle)
        }
        return nil
    }

    /// Returns the appropriate Paywall context if Print Room export uses an Ag47+ mount, hidden `• Ag47` plaque, custom artist signature, dual recipe card, or exhausted paper box.
    func lockedPrintExportContext(
        matStyle: PrintMatStyle,
        showBrandStamp: Bool,
        dualCardExport: Bool,
        artistNote: String = ""
    ) -> Ag47PaywallContext? {
        if !isMatStyleUnlocked(matStyle) {
            return .proMount(name: matStyle.shortZh)
        }
        let hasCustomSignature = !artistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if matStyle.supportsExhibitionPlaque && (!showBrandStamp || hasCustomSignature) && !canHideBrandStamp {
            return .brandStamp
        }
        if dualCardExport && !canExportRecipeCard {
            return .recipeCard
        }
        if !canExportFromDarkroom {
            return .darkroomPrints
        }
        return nil
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        freePrintsUsed = defaults.integer(forKey: printsUsedKey)
        totalSuccessfulPrints = defaults.integer(forKey: totalPrintsKey)
        #if DEBUG
        let envSim = ProcessInfo.processInfo.environment["PLATA_SIMULATE_FREE_TIER"] == "1"
        simulateFreeTierPreview = envSim || defaults.bool(forKey: simulateFreeTierKey)
        #else
        simulateFreeTierPreview = defaults.bool(forKey: simulateFreeTierKey)
        #endif
        if !Self.paywallEnabled {
            isDarkroomUnlocked = true
            return
        }
        updatesTask = listenForTransactions()
        promotedIntentsTask = listenForPromotedPurchaseIntents()
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit {
        updatesTask?.cancel()
        promotedIntentsTask?.cancel()
    }

    func recordDarkroomPrintUsed(consumeFreeTrialOverride: Bool? = nil) {
        totalSuccessfulPrints += 1
        defaults.set(totalSuccessfulPrints, forKey: totalPrintsKey)
        let shouldConsume = consumeFreeTrialOverride ?? (isPaywallEnforced && !hasProAccess)
        if shouldConsume {
            freePrintsUsed += 1
            defaults.set(freePrintsUsed, forKey: printsUsedKey)
        }
    }

    func resetSimulatedTrialPrints() {
        freePrintsUsed = 0
        defaults.set(0, forKey: printsUsedKey)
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
        if simulateFreeTierPreview && !Self.paywallEnabled {
            simulateFreeTierPreview = false
            isDarkroomUnlocked = true
            errorMessage = nil
            return true
        }
        guard !isPurchasing else { return false }
        isPurchasing = true
        errorMessage = nil
        defer { isPurchasing = false }
        guard let product else {
            await loadProducts()
            if self.product == nil && errorMessage == nil {
                errorMessage = PlataL10n.translate("商品信息加载中，请稍后重试。")
            }
            // Always show a newly fetched price before asking StoreKit to charge.
            return false
        }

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
        if simulateFreeTierPreview && !Self.paywallEnabled {
            simulateFreeTierPreview = false
            isDarkroomUnlocked = true
            return
        }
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

    /// Handles App Store Promoted In-App Purchase intents (StoreKit 2, iOS 16.4+)
    /// so tapping `Ag47+` directly on the App Store product page completes smoothly in-app.
    /// [P2-1a 修复] 增加 `!self.isPurchasing` 重入互斥锁与诊断日志：
    /// 若用户已在 App 内点击购买弹窗且 StoreKit 交易尚未返回，忽略并发到达的 Promoted PurchaseIntent，避免重复拉起系统支付面板。
    private func listenForPromotedPurchaseIntents() -> Task<Void, Never> {
        Task { @MainActor [weak self] in
            for await intent in PurchaseIntent.intents {
                guard let self else { break }
                guard intent.product.id == Self.darkroomProProductId else { continue }
                self.product = intent.product
                await self.refreshEntitlements()
                guard !self.isDarkroomUnlocked, !self.isPurchasing else {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Store",
                        "Skipped promoted purchase intent (unlocked=\(self.isDarkroomUnlocked), isPurchasing=\(self.isPurchasing))"
                    )
                    continue
                }
                LaunchDiagnosticsLogger.shared.log(category: "Store", "Processing App Store promoted purchase intent for Ag47+")
                _ = await self.purchaseDarkroomPro()
            }
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw NSError(domain: "PLATA.Store", code: -1, userInfo: [NSLocalizedDescriptionKey: PlataL10n.translate("购买凭据校验失败")])
        case .verified(let safe):
            return safe
        }
    }
}
