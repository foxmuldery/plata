import Foundation
import XCTest
@testable import PLATA

final class StoreReviewPolicyTests: XCTestCase {

    private func makeDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var comps = DateComponents()
        comps.year = year; comps.month = month; comps.day = day; comps.hour = 12
        return cal.date(from: comps)!
    }

    /// 1. 未达活跃天数/保存次数门槛时严格拦截
    func testBlocksWhenEngagementThresholdNotReached() {
        var history = StoreReviewHistory()
        history.activeDayKeys = ["2026-12-01", "2026-12-02"]
        history.savedPrintCount = 2
        history.completedExportCount = 2
        history.developedRollCount = 1
        history.savedRecipeCount = 1

        XCTAssertFalse(StoreReviewPolicy.hasReachedEngagementThreshold(history))
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(for: .printExported, history: history, appVersion: "1.1"))
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(for: .superSnapRollDeveloped, history: history, appVersion: "1.1"))
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(for: .customRecipeSaved, history: history, appVersion: "1.1"))
    }

    /// 2. 活跃 >= 3 天 + 里程碑完成放行（无对应里程碑仍拦截）
    func testAllowsAfterThreeActiveDaysWithCompletedMilestone() {
        var history = StoreReviewHistory()
        history.activeDayKeys = ["2026-12-01", "2026-12-02", "2026-12-03"]
        history.savedPrintCount = 1
        history.developedRollCount = 1

        XCTAssertTrue(StoreReviewPolicy.hasReachedEngagementThreshold(history))
        XCTAssertTrue(StoreReviewPolicy.shouldRequestReview(for: .superSnapRollDeveloped, history: history, appVersion: "1.1"))
        // Export milestone not yet completed -> still blocked
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(for: .printExported, history: history, appVersion: "1.1"))
    }

    /// 3. 保存 >= 3 张成片 + 里程碑完成放行
    func testAllowsAfterThreeSavedPrintsWithCompletedExportMilestone() {
        var history = StoreReviewHistory()
        history.activeDayKeys = ["2026-12-11"]
        history.savedPrintCount = 3
        history.completedExportCount = 3

        XCTAssertTrue(StoreReviewPolicy.hasReachedEngagementThreshold(history))
        XCTAssertTrue(StoreReviewPolicy.shouldRequestReview(for: .printExported, history: history, appVersion: "1.1"))
    }

    /// 4. 键盘弹出 / 忙碌状态（渲染导出、拍照、弹窗遮挡）强拦截
    func testBlocksWhenBusyOrKeyboardVisible() {
        var history = StoreReviewHistory()
        history.activeDayKeys = ["2026-12-01", "2026-12-02", "2026-12-03"]
        history.savedPrintCount = 5
        history.completedExportCount = 5

        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(
            for: .printExported, history: history, appVersion: "1.1", isBusy: true, isKeyboardVisible: false
        ))
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(
            for: .printExported, history: history, appVersion: "1.1", isBusy: false, isKeyboardVisible: true
        ))
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(
            for: .printExported, history: history, appVersion: "   ", isBusy: false, isKeyboardVisible: false
        ))
    }

    /// 5. 同版本号防重 + 89 天冷却拦截 + 91 天跨版本放行
    func testSingleVersionDedupAndNinetyDayCrossVersionCooldown() {
        let day0 = makeDate(2026, 12, 11)
        let day89 = day0.addingTimeInterval(89 * 86_400)
        let day91 = day0.addingTimeInterval(91 * 86_400)

        var history = StoreReviewHistory()
        history.activeDayKeys = ["2026-12-09", "2026-12-10", "2026-12-11"]
        history.savedPrintCount = 4
        history.completedExportCount = 4
        history.recordPrompted(appVersion: "1.1", at: day0)

        // Same version blocked even after 91 days
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(
            for: .printExported, history: history, appVersion: "1.1", now: day91
        ))
        // Different version at 89 days still blocked by 90-day cooldown
        XCTAssertFalse(StoreReviewPolicy.shouldRequestReview(
            for: .printExported, history: history, appVersion: "1.2", now: day89
        ))
        // Different version at 91 days allowed
        XCTAssertTrue(StoreReviewPolicy.shouldRequestReview(
            for: .printExported, history: history, appVersion: "1.2", now: day91
        ))
    }

    /// 6. StoreReviewHistory Codable 持久化往返一致 + App Store 写评直链格式精确校验
    func testHistoryCodableRoundTripAndWriteReviewURL() throws {
        let now = makeDate(2026, 12, 11)
        var original = StoreReviewHistory(
            activeDayKeys: ["2026-12-09", "2026-12-10", "2026-12-11"],
            savedPrintCount: 4,
            completedExportCount: 3,
            developedRollCount: 1,
            savedRecipeCount: 2,
            lastPromptedVersion: "1.1",
            lastPromptedAt: now
        )
        original.recordActiveDay(at: now)

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StoreReviewHistory.self, from: data)
        XCTAssertEqual(decoded, original)

        XCTAssertEqual(
            StoreReviewPolicy.writeReviewURLString,
            "https://apps.apple.com/app/id6843315705?action=write-review"
        )
        XCTAssertEqual(StoreReviewPolicy.writeReviewURL?.absoluteString, StoreReviewPolicy.writeReviewURLString)
    }

    /// 7. [P1-1 回归测试] SuperSnap 收卷转场至接触印相表时，onDisappear 的 cancelPendingPrompt() 不会误杀待触发评分，
    /// 而键盘弹出（includeTransitionMilestones: true）或暗房普通离场则会立即取消。
    @MainActor
    func testPrompterPreservesSuperSnapRollMilestoneAcrossViewDisappearTransition() {
        let suiteName = "ag47_review_prompter_test_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let prompter = AppReviewPrompter(defaults: testDefaults)
        prompter.recordActiveDay(at: makeDate(2026, 12, 9))
        prompter.recordActiveDay(at: makeDate(2026, 12, 10))
        prompter.recordActiveDay(at: makeDate(2026, 12, 11))

        // 暗房导出里程碑：普通视图消失应立即取消
        prompter.recordPrintExportedAndMaybePrompt { false }
        XCTAssertTrue(prompter.hasPendingPrompt)
        XCTAssertEqual(prompter.pendingMilestone, .printExported)
        prompter.cancelPendingPrompt()
        XCTAssertFalse(prompter.hasPendingPrompt)

        // SuperSnap 显影里程碑：盲拍页关闭转场至印相表触发的普通 cancelPendingPrompt() 必须保留任务
        prompter.recordSuperSnapRollDevelopedAndMaybePrompt(frameCount: 6) { false }
        XCTAssertTrue(prompter.hasPendingPrompt)
        XCTAssertEqual(prompter.pendingMilestone, .superSnapRollDeveloped)

        prompter.cancelPendingPrompt() // 模拟 SuperSnapScreenView.onDisappear
        XCTAssertTrue(prompter.hasPendingPrompt, "SuperSnap roll transition into ContactSheetView must not kill the 700ms review prompt")

        // 键盘弹出（includeTransitionMilestones: true）必须无条件取消
        prompter.cancelPendingPrompt(includeTransitionMilestones: true)
        XCTAssertFalse(prompter.hasPendingPrompt)
        XCTAssertNil(prompter.pendingMilestone)
    }

    /// 8. [P0 回归测试] 保存自定义配方卡时弹窗正在关闭（调用瞬间 busy=true），
    /// 700ms settle delay 之后变为空闲（busy=false），不得提前误杀 .customRecipeSaved。
    @MainActor
    func testCustomRecipeSavedSucceedsWhenSheetDismissesDuringSettleDelay() async {
        let suiteName = "ag47_review_p0_dismiss_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        var isSheetOpen = true
        var promptedMilestones: [StoreReviewMilestone] = []
        let exp = expectation(description: "Review requested after sheet dismisses")

        let prompter = AppReviewPrompter(
            defaults: testDefaults,
            settleDelayNanoseconds: 60_000_000,
            appVersionProvider: { "1.0.5" },
            requestReviewHandler: { milestone in
                promptedMilestones.append(milestone)
                exp.fulfill()
                return true
            }
        )
        prompter.recordActiveDay(at: makeDate(2026, 12, 9))
        prompter.recordActiveDay(at: makeDate(2026, 12, 10))
        prompter.recordActiveDay(at: makeDate(2026, 12, 11))

        prompter.recordCustomRecipeSavedAndMaybePrompt { isSheetOpen }
        XCTAssertTrue(prompter.hasPendingPrompt, "Sheet still dismissing at call time must still queue settle check")
        XCTAssertEqual(prompter.pendingMilestone, .customRecipeSaved)

        // Simulate RecipeShareSheet dismissal completing before settle delay finishes.
        isSheetOpen = false
        await fulfillment(of: [exp], timeout: 1.5)
        XCTAssertEqual(promptedMilestones, [.customRecipeSaved])
    }

    /// 9. [P0 边界测试] settle delay 结束后仍处于 busy=true，则必须拦截且不计入已弹记录。
    @MainActor
    func testCustomRecipeSavedBlockedWhenStillBusyAfterSettleDelay() async {
        let suiteName = "ag47_review_p0_busy_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        var callCount = 0
        let prompter = AppReviewPrompter(
            defaults: testDefaults,
            settleDelayNanoseconds: 40_000_000,
            appVersionProvider: { "1.0.5" },
            requestReviewHandler: { _ in
                callCount += 1
                return true
            }
        )
        prompter.recordActiveDay(at: makeDate(2026, 12, 9))
        prompter.recordActiveDay(at: makeDate(2026, 12, 10))
        prompter.recordActiveDay(at: makeDate(2026, 12, 11))

        prompter.recordCustomRecipeSavedAndMaybePrompt { true }
        try? await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(callCount, 0)
        XCTAssertFalse(prompter.hasPendingPrompt)
    }

    /// 10. [P1 回归测试] 标准相机/快拍直出只静默计数（绝不打断取景），
    /// 满 3 张后进入暗房空闲态才允许触发一次 .cameraCaptureReviewed。
    @MainActor
    func testCameraCaptureCountsTowardThresholdWithoutPromptingInViewfinderAndPromptsWhenIdle() async {
        let suiteName = "ag47_review_p1_capture_\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        var prompted: [StoreReviewMilestone] = []
        let exp = expectation(description: "Idle review triggered after 3 captures")
        let prompter = AppReviewPrompter(
            defaults: testDefaults,
            settleDelayNanoseconds: 30_000_000,
            appVersionProvider: { "1.0.5" },
            requestReviewHandler: { milestone in
                prompted.append(milestone)
                exp.fulfill()
                return true
            }
        )

        prompter.recordCameraCaptureSaved(dedupToken: "cap-1")
        prompter.recordCameraCaptureSaved(dedupToken: "cap-2")
        prompter.recordCameraCaptureSaved(dedupToken: "cap-2") // deduped
        XCTAssertFalse(prompter.hasPendingPrompt)

        prompter.maybePromptAfterCameraCapturesIfIdle { false }
        XCTAssertFalse(prompter.hasPendingPrompt, "2 unique captures must not meet threshold")

        prompter.recordCameraCaptureSaved(dedupToken: "cap-3")
        XCTAssertFalse(prompter.hasPendingPrompt, "Camera capture itself must never prompt in viewfinder")

        prompter.maybePromptAfterCameraCapturesIfIdle { false }
        XCTAssertTrue(prompter.hasPendingPrompt)
        await fulfillment(of: [exp], timeout: 1.5)
        XCTAssertEqual(prompted, [.cameraCaptureReviewed])
    }

    /// 11. 兼容旧版本 UserDefaults JSON（缺少 capturedPhotoCount 字段）并校验支持页链接。
    func testHistoryBackwardCompatibleDecodingAndSupportURL() throws {
        let legacyJSON = """
        {
          "activeDayKeys": ["2026-12-09", "2026-12-10", "2026-12-11"],
          "savedPrintCount": 3,
          "completedExportCount": 2,
          "developedRollCount": 1,
          "savedRecipeCount": 1
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(StoreReviewHistory.self, from: legacyJSON)
        XCTAssertEqual(decoded.capturedPhotoCount, 0)
        XCTAssertEqual(decoded.savedPrintCount, 3)
        XCTAssertEqual(decoded.savedRecipeCount, 1)
        XCTAssertEqual(StoreReviewPolicy.supportURLString, "https://ag47.foxlaoy.com/support")
        XCTAssertEqual(StoreReviewPolicy.supportURL?.absoluteString, StoreReviewPolicy.supportURLString)
    }
}
