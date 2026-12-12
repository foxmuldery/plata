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
    private var history: StoreReviewHistory
    private var isKeyboardVisible: Bool = false
    private var pendingTask: Task<Void, Never>?
    private(set) var pendingMilestone: StoreReviewMilestone?
    private var recordedSessionPrintTokens: Set<String> = []
    /// [P1-1b 修复] 持有 NotificationCenter block 观察者令牌，在 `deinit`（含单元测试多实例构造）时显式注销，防止句柄累积泄漏。
    private nonisolated(unsafe) var notificationTokens: [NSObjectProtocol] = []

    var hasPendingPrompt: Bool {
        guard let pendingTask else { return false }
        return !pendingTask.isCancelled
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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

    // MARK: - Internal Scheduling & StoreKit Invocation

    private func schedulePromptIfEligible(
        for milestone: StoreReviewMilestone,
        isBusyProvider: @escaping @MainActor () -> Bool
    ) {
        let appVersion = currentAppVersion()
        guard StoreReviewPolicy.shouldRequestReview(
            for: milestone,
            history: history,
            appVersion: appVersion,
            now: Date(),
            isBusy: isBusyProvider(),
            isKeyboardVisible: isKeyboardVisible
        ) else {
            return
        }

        pendingTask?.cancel()
        pendingMilestone = milestone
        pendingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: StoreReviewPolicy.settleDelayNanoseconds)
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
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
            ?? LaunchDiagnosticsLogger.appVersion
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
