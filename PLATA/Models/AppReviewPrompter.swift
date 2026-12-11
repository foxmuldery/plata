import Foundation
import StoreKit
import UIKit

/// Lightweight iOS StoreKit + UIKit adapter wrapping `StoreReviewPolicy`.
/// Tracks real-time keyboard visibility, delays 700ms before re-verifying live idle state,
/// cancels pending prompts on view disappearance, and provides a direct manual review URL opener.
@MainActor
final class AppReviewPrompter {
    static let shared = AppReviewPrompter()

    private let storageKey = "ag47_store_review_history_v1"
    private let defaults: UserDefaults
    private var history: StoreReviewHistory
    private var isKeyboardVisible: Bool = false
    private var pendingTask: Task<Void, Never>?
    private var recordedSessionPrintTokens: Set<String> = []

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

    /// Cancels any delayed prompt if the user navigates away before the 700ms settle window finishes.
    func cancelPendingPrompt() {
        pendingTask?.cancel()
        pendingTask = nil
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
        pendingTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: StoreReviewPolicy.settleDelayNanoseconds)
            guard !Task.isCancelled, let self else { return }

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
        center.addObserver(
            forName: UIResponder.keyboardWillShowNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isKeyboardVisible = true
                self?.cancelPendingPrompt()
            }
        }
        center.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isKeyboardVisible = false
            }
        }
    }
}
