import Foundation
import StoreKit
import UIKit

/// Lightweight iOS StoreKit + UIKit adapter wrapping `StoreReviewPolicy`.
/// Tracks real-time keyboard visibility, delays 700ms before re-verifying live idle state,
/// cancels pending prompts on view disappearance (while preserving intentional roll-develop
/// transitions into `ContactSheetView`), and provides a direct manual review URL opener.
@MainActor
final class AppReviewPrompter {
    static let shared = AppReviewPrompter()

    private let storageKey = "ag47_store_review_history_v1"
    private let defaults: UserDefaults
    private let settleDelayNanoseconds: UInt64
    private let appVersionProvider: () -> String
    private let requestReviewHandler: (@MainActor (StoreReviewMilestone) -> Bool)?
    private var history: StoreReviewHistory
    private var isKeyboardVisible: Bool = false
    private var pendingTask: Task<Void, Never>?
    private(set) var pendingMilestone: StoreReviewMilestone?
    private var recordedSessionPrintTokens: Set<String> = []
    private var recordedSessionCaptureTokens: Set<String> = []
    /// [P1-1b 修复] 持有 NotificationCenter block 观察者令牌，在 `deinit`（含单元测试多实例构造）时显式注销，防止句柄累积泄漏。
    private nonisolated(unsafe) var notificationTokens: [NSObjectProtocol] = []

    var hasPendingPrompt: Bool {
        guard let pendingTask else { return false }
        return !pendingTask.isCancelled
    }

    init(
        defaults: UserDefaults = .standard,
        settleDelayNanoseconds: UInt64 = StoreReviewPolicy.settleDelayNanoseconds,
        appVersionProvider: (() -> String)? = nil,
        requestReviewHandler: (@MainActor (StoreReviewMilestone) -> Bool)? = nil
    ) {
        self.defaults = defaults
        self.settleDelayNanoseconds = settleDelayNanoseconds
        self.appVersionProvider = appVersionProvider ?? {
            (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
                ?? LaunchDiagnosticsLogger.appVersion
        }
        self.requestReviewHandler = requestReviewHandler
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(StoreReviewHistory.self, from: data) {
            self.history = decoded
        } else {
            self.history = StoreReviewHistory()
        }
        observeKeyboardNotifications()
    }

    deinit {
        let center = NotificationCenter.default
        for token in notificationTokens {
            center.removeObserver(token)
        }
    }

    // MARK: - Activity & Milestone Recording

    func recordActiveDay(at date: Date = Date()) {
        let beforeCount = history.activeDayKeys.count
        history.recordActiveDay(at: date)
        if history.activeDayKeys.count != beforeCount {
            persist()
        }
    }

    /// Records a successfully saved/exported print (deduped by optional token so retries don't inflate count)
    /// and schedules an idle-guarded StoreKit review check.
    func recordPrintExportedAndMaybePrompt(
        dedupToken: String? = nil,
        isBusyProvider: @escaping @MainActor () -> Bool
    ) {
        if let token = dedupToken {
            guard recordedSessionPrintTokens.insert(token).inserted else { return }
        }
        history.recordActiveDay()
        history.savedPrintCount += 1
        history.completedExportCount += 1
        persist()
        schedulePromptIfEligible(for: .printExported, isBusyProvider: isBusyProvider)
    }

    /// Records a developed SuperSnap blind roll (minimum 6 frames to represent a real shooting roll)
    /// and schedules an idle-guarded StoreKit review check.
    func recordSuperSnapRollDevelopedAndMaybePrompt(
        frameCount: Int,
        isBusyProvider: @escaping @MainActor () -> Bool
    ) {
        guard frameCount >= 6 else { return }
        history.recordActiveDay()
        history.developedRollCount += 1
        persist()
        schedulePromptIfEligible(for: .superSnapRollDeveloped, isBusyProvider: isBusyProvider)
    }

    /// Records a saved custom darkroom toning card recipe and schedules an idle-guarded StoreKit review check.
    func recordCustomRecipeSavedAndMaybePrompt(
        isBusyProvider: @escaping @MainActor () -> Bool
    ) {
        history.recordActiveDay()
        history.savedRecipeCount += 1
        persist()
        schedulePromptIfEligible(for: .customRecipeSaved, isBusyProvider: isBusyProvider)
    }

    /// Silently records a successfully saved standard camera or QuickSnap photo toward the
    /// engagement threshold. Never prompts while the user is in the viewfinder or bursting.
    func recordCameraCaptureSaved(dedupToken: String? = nil) {
        if let token = dedupToken {
            guard recordedSessionCaptureTokens.insert(token).inserted else { return }
        }
        history.recordActiveDay()
        history.savedPrintCount += 1
        history.capturedPhotoCount += 1
        persist()
    }

    /// Evaluates whether accumulated camera/QuickSnap captures may quietly trigger a review
    /// prompt once the user has left the viewfinder and landed in an idle editor surface.
    func maybePromptAfterCameraCapturesIfIdle(
        isBusyProvider: @escaping @MainActor () -> Bool
    ) {
        schedulePromptIfEligible(for: .cameraCaptureReviewed, isBusyProvider: isBusyProvider)
    }

    /// [P1-1a 修复] 取消尚未到期的 700ms 延迟评分检查：
    /// - 修改原因：在 `SuperSnapScreenView.triggerRewindAndDevelop()` 中，`onOpenContactSheet(developed)` 会立即关闭盲拍页
    ///   并转场至 `ContactSheetView`，导致 `SuperSnapScreenView.onDisappear` 在毫秒级内调用 `cancelPendingPrompt()`，
    ///   将刚刚登记的 `.superSnapRollDeveloped` 700ms 延迟任务直接掐死（100% 永不触发）。
    /// - 边界防护：
    ///   1) 普通视图消失（`includeTransitionMilestones == false`）时，仅取消暗房成片/配方类里程碑，保留正处于转场至印相表途中的 `.superSnapRollDeveloped`；
    ///   2) 键盘弹出（`includeTransitionMilestones == true`）或显式强取消时，无条件取消所有待执行任务。
    func cancelPendingPrompt(includeTransitionMilestones: Bool = false) {
        if !includeTransitionMilestones, pendingMilestone == .superSnapRollDeveloped {
            return
        }
        pendingTask?.cancel()
        pendingTask = nil
        pendingMilestone = nil
    }

    /// Restrained manual App Store review deep-link (unaffected by Apple's 3-per-365-days prompt cap).
    func openAppStoreWriteReview() {
        guard let url = StoreReviewPolicy.writeReviewURL else { return }
        UIApplication.shared.open(url)
    }

    /// Neutral support & feedback page link (no sentiment pre-screening or review gating).
    func openSupportPage() {
        guard let url = StoreReviewPolicy.supportURL else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Internal Scheduling & StoreKit Invocation

    private func schedulePromptIfEligible(
        for milestone: StoreReviewMilestone,
        isBusyProvider: @escaping @MainActor () -> Bool
    ) {
        let appVersion = currentAppVersion()
        // Check non-transient policy gates upfront, deferring live `isBusyProvider()` until after
        // the 700ms settle delay so dismissing sheets (e.g. RecipeShareSheet) are not prematurely killed.
        guard StoreReviewPolicy.shouldRequestReview(
            for: milestone,
            history: history,
            appVersion: appVersion,
            now: Date(),
            isBusy: false,
            isKeyboardVisible: isKeyboardVisible
        ) else {
            return
        }

        pendingTask?.cancel()
        pendingMilestone = milestone
        let delayNs = self.settleDelayNanoseconds
        pendingTask = Task { @MainActor [weak self] in
            if delayNs > 0 {
                try? await Task.sleep(nanoseconds: delayNs)
            }
            guard !Task.isCancelled, let self else { return }
            defer {
                if self.pendingMilestone == milestone {
                    self.pendingMilestone = nil
                    self.pendingTask = nil
                }
            }

            let now = Date()
            let version = self.currentAppVersion()
            guard StoreReviewPolicy.shouldRequestReview(
                for: milestone,
                history: self.history,
                appVersion: version,
                now: now,
                isBusy: isBusyProvider(),
                isKeyboardVisible: self.isKeyboardVisible
            ) else {
                return
            }

            if let handler = self.requestReviewHandler {
                guard handler(milestone) else { return }
                self.history.recordPrompted(appVersion: version, at: now)
                self.persist()
                return
            }

            guard let scene = self.activeForegroundWindowScene() else { return }

            self.history.recordPrompted(appVersion: version, at: now)
            self.persist()
            LaunchDiagnosticsLogger.shared.log(
                category: "Review",
                "Requested native StoreKit review (milestone=\(milestone.rawValue), v=\(version), days=\(self.history.activeDayKeys.count), prints=\(self.history.savedPrintCount))"
            )

            if #available(iOS 18.0, *) {
                AppStore.requestReview(in: scene)
            } else {
                SKStoreReviewController.requestReview(in: scene)
            }
        }
    }

    private func activeForegroundWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first(where: { $0.activationState == .foregroundInactive })
    }

    private func currentAppVersion() -> String {
        appVersionProvider()
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        defaults.set(data, forKey: storageKey)
    }

    private func observeKeyboardNotifications() {
        let center = NotificationCenter.default
        let showToken = center.addObserver(
            forName: UIResponder.keyboardWillShowNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isKeyboardVisible = true
                self?.cancelPendingPrompt(includeTransitionMilestones: true)
            }
        }
        let hideToken = center.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isKeyboardVisible = false
            }
        }
        notificationTokens = [showToken, hideToken]
    }
}
