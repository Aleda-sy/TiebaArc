import UIKit
import UserNotifications
import XCTest
@testable import TiebaArc

@MainActor
final class P49ExperienceTests: XCTestCase {
    private func account(_ uid: String = "49") -> Account {
        Account(uid: uid, name: "P49 签到", portrait: "", bduss: "bduss",
                stoken: "stoken", tbs: "tbs", zid: "", cookie: "")
    }

    func testHeroHiddenSourceFollowsOpenSelectionCancelAndClose() {
        let state = PhotoTransitionState()
        let first = PhotoSourceID(postID: 49, index: 0)
        let second = PhotoSourceID(postID: 49, index: 1)
        state.register(first, photoID: "first")
        state.register(second, photoID: "second")

        state.begin(at: first)
        XCTAssertTrue(state.isSourceHidden(first))
        XCTAssertFalse(state.isSourceHidden(second))

        state.select(photoID: "second")
        XCTAssertFalse(state.isSourceHidden(first))
        XCTAssertTrue(state.isSourceHidden(second))

        // Interactive cancellation keeps the viewer presented and the current source hidden.
        XCTAssertTrue(state.isSourceHidden(second))

        state.select(photoID: "picpage-only")
        XCTAssertNil(state.sourceID)
        XCTAssertFalse(state.isSourceHidden(first))
        XCTAssertFalse(state.isSourceHidden(second))

        state.select(photoID: "second")
        state.end()
        XCTAssertFalse(state.isSourceHidden(first))
        XCTAssertFalse(state.isSourceHidden(second))
    }

    func testSignerReportsConfigurationStageBeforeConfigurationRequest() async {
        var latestStage = ""
        var stageAtRequest = ""
        var final: OKSigner.SignProgress?
        let client = OKSigner.Client(account: { self.account() }, post: { _ in
            stageAtRequest = latestStage
            throw URLError(.timedOut)
        }, delay: {})

        let result = await OKSigner.run(account: account(), client: client) { progress in
            latestStage = progress.stage
            final = progress
        }

        XCTAssertFalse(result)
        XCTAssertEqual(stageAtRequest, "正在获取签到配置…")
        XCTAssertTrue(final?.finished == true)
        XCTAssertTrue(final?.errorText?.contains("签到请求超时") == true)
    }

    func testSignInFinishDispatchesOneSystemNotificationPayload() async {
        let ended = expectation(description: "background task ends")
        let notified = expectation(description: "completion notification dispatched")
        let background = P49BackgroundProbe()
        background.didEnd = { ended.fulfill() }
        var payload: (message: String, succeeded: Bool)?
        let manager = SignInManager(
            backgroundTasks: background.client,
            completionNotificationsEnabled: { true },
            completionNotifier: { message, succeeded in
                payload = (message, succeeded)
                notified.fulfill()
            },
            runner: { _, _, report in
                report(.init(total: 5, signedCount: 5, successCount: 2,
                             skippedCount: 3, finished: true, completedNormally: true))
                return true
            })

        manager.start(account: account())
        await fulfillment(of: [ended, notified], timeout: 1)

        XCTAssertEqual(payload?.message, "签到结束：成功 2 / 跳过 3 / 失败 0")
        XCTAssertEqual(payload?.succeeded, true)
        XCTAssertEqual(background.ended.count, 1)
    }

    func testStallWatchdogEndsAQueuedSignerWithoutProgress() async {
        let started = expectation(description: "runner starts")
        let ended = expectation(description: "stalled run ends")
        let background = P49BackgroundProbe()
        background.didEnd = { ended.fulfill() }
        let manager = SignInManager(
            backgroundTasks: background.client,
            stallTimeout: .milliseconds(80),
            runner: { _, _, _ in
                started.fulfill()
                try? await Task.sleep(for: .seconds(10))
                return false
            })

        manager.start(account: account())
        await fulfillment(of: [started, ended], timeout: 1)

        XCTAssertFalse(manager.isRunning)
        XCTAssertTrue(manager.progress?.finished == true)
        XCTAssertTrue(manager.resultText?.contains("长时间无进度") == true)
    }

    func testNotificationPermissionPolicyOnlyRequestsWhenUndetermined() {
        XCTAssertEqual(SignInNotificationPolicy.decision(for: .notDetermined), .request)
        XCTAssertEqual(SignInNotificationPolicy.decision(for: .authorized), .authorized)
        XCTAssertEqual(SignInNotificationPolicy.decision(for: .provisional), .authorized)
        XCTAssertEqual(SignInNotificationPolicy.decision(for: .ephemeral), .authorized)
        XCTAssertEqual(SignInNotificationPolicy.decision(for: .denied), .unavailable)
        XCTAssertEqual(
            SignInCompletionNotice.body(success: 2, skipped: 3, failed: 1,
                                        errorText: "甲吧：服务异常\n乙吧：重试"),
            "签到结束：成功 2 / 跳过 3 / 失败 1\n甲吧：服务异常")
    }
}

@MainActor
private final class P49BackgroundProbe {
    var ended: [UIBackgroundTaskIdentifier] = []
    var didEnd: (() -> Void)?

    var client: SignInManager.BackgroundTaskClient {
        .init(begin: { _ in UIBackgroundTaskIdentifier(rawValue: 49) },
              end: { id in
                  self.ended.append(id)
                  self.didEnd?()
              })
    }
}
