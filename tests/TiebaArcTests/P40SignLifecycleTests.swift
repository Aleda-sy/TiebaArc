import UIKit
import XCTest
@testable import TiebaArc

@MainActor
final class P40SignLifecycleTests: XCTestCase {
    private func account(_ uid: String = "40") -> Account {
        Account(uid: uid, name: "离线签到测试", portrait: "", bduss: "fixture-bduss",
                stoken: "fixture-stoken", tbs: "fixture-tbs", zid: "", cookie: "")
    }

    func testStartSurvivesCallerCompletionAndRejectsDuplicateRuns() async {
        let started = expectation(description: "owned operation starts")
        let ended = expectation(description: "background assertion ends")
        let background = SignBackgroundProbe()
        background.didEnd = { ended.fulfill() }
        let gate = SignOperationGate(started: started)
        let manager = SignInManager(backgroundTasks: background.client, runner: gate.run)
        let starter = Task { manager.start(account: account()) }
        let accepted = await starter.value
        XCTAssertTrue(accepted)
        await fulfillment(of: [started], timeout: 1)
        XCTAssertTrue(manager.isRunning)
        XCTAssertFalse(manager.start(account: account()))
        XCTAssertEqual(background.beginCount, 1)

        gate.complete(success: true)
        await fulfillment(of: [ended], timeout: 1)
        XCTAssertFalse(manager.isRunning)
        XCTAssertEqual(manager.progress?.successCount, 2)
        XCTAssertTrue(manager.completionToast?.succeeded == true)
        XCTAssertTrue(manager.resultText?.contains("成功 2") == true)
        XCTAssertTrue(manager.resultText?.contains("跳过 3") == true)
        XCTAssertEqual(background.ended.count, 1)
    }

    func testExpirationCancelsWorkEndsAssertionAndCannotBeOverwrittenByLateProgress() async {
        let started = expectation(description: "operation starts before expiration")
        let cancelled = expectation(description: "expiration cancels owned operation")
        let background = SignBackgroundProbe()
        let gate = SignOperationGate(started: started, cancelled: cancelled)
        var successCount = 0
        let manager = SignInManager(backgroundTasks: background.client, runner: gate.run)
        manager.start(account: account(), onSuccess: { _, _ in successCount += 1 })
        await fulfillment(of: [started], timeout: 1)

        background.expiration?()
        await fulfillment(of: [cancelled], timeout: 1)
        XCTAssertFalse(manager.isRunning)
        XCTAssertTrue(manager.progress?.finished == true)
        XCTAssertTrue(manager.resultText?.contains("后台执行时间") == true)
        XCTAssertEqual(background.ended.count, 1)
        let toastID = manager.completionToast?.id
        gate.publishSuccess()
        XCTAssertEqual(manager.completionToast?.id, toastID)
        XCTAssertTrue(manager.resultText?.contains("后台执行时间") == true)
        XCTAssertEqual(successCount, 0)
        gate.complete(success: true)
    }

    func testManualStopPreservesProgressAndPublishesOneSummary() async {
        let started = expectation(description: "operation starts before manual stop")
        let background = SignBackgroundProbe()
        let gate = SignOperationGate(started: started)
        let manager = SignInManager(backgroundTasks: background.client, runner: gate.run)
        manager.start(account: account())
        await fulfillment(of: [started], timeout: 1)
        manager.stop()
        let toastID = manager.completionToast?.id
        manager.stop()
        XCTAssertFalse(manager.isRunning)
        XCTAssertEqual(manager.progress?.successCount, 1)
        XCTAssertTrue(manager.resultText?.contains("签到已停止") == true)
        XCTAssertEqual(manager.completionToast?.id, toastID)
        XCTAssertEqual(background.ended.count, 1)
        manager.dismissCompletionToast(id: UUID())
        XCTAssertEqual(manager.completionToast?.id, toastID)
        if let toastID { manager.dismissCompletionToast(id: toastID) }
        XCTAssertNil(manager.completionToast)
        gate.complete(success: false)
    }

    func testAccountSwitchCancelsOldRunButCredentialRefreshDoesNot() async {
        let started = expectation(description: "operation starts before account switch")
        let background = SignBackgroundProbe()
        let gate = SignOperationGate(started: started)
        let manager = SignInManager(backgroundTasks: background.client, runner: gate.run)
        manager.start(account: account())
        await fulfillment(of: [started], timeout: 1)
        manager.accountDidChange(to: "40")
        XCTAssertTrue(manager.isRunning)
        manager.accountDidChange(to: "41")
        XCTAssertFalse(manager.isRunning)
        XCTAssertTrue(manager.resultText?.contains("账号已切换或退出") == true)
        XCTAssertEqual(background.ended.count, 1)
        gate.complete(success: true)
    }

    func testAccountChangeDuringPreparationDoesNotRunSigner() async {
        let started = expectation(description: "preparation starts")
        let ended = expectation(description: "preparation rejection finishes")
        let background = SignBackgroundProbe()
        background.didEnd = { ended.fulfill() }
        var continuation: CheckedContinuation<Account?, Never>?
        var ran = false
        let manager = SignInManager(backgroundTasks: background.client, runner: { _, _, _ in
            ran = true
            return true
        })
        manager.start(account: account(), prepareAccount: {
            await withCheckedContinuation { value in
                continuation = value
                started.fulfill()
            }
        })
        await fulfillment(of: [started], timeout: 1)
        continuation?.resume(returning: account("41"))
        await fulfillment(of: [ended], timeout: 1)
        XCTAssertFalse(ran)
        XCTAssertFalse(manager.isRunning)
        XCTAssertTrue(manager.resultText?.contains("账号已切换或退出") == true)
    }

    func testOldExpirationAndProgressCannotStopOrOverwriteRestartedRun() async {
        let firstStarted = expectation(description: "first run starts")
        let secondStarted = expectation(description: "next account run starts")
        let ended = expectation(description: "next account run completes")
        let background = SignBackgroundProbe()
        let first = SignOperationGate(started: firstStarted)
        let second = SignOperationGate(started: secondStarted)
        let manager = SignInManager(backgroundTasks: background.client, runner: { account, options, report in
            if account.uid == "40" { return await first.run(account, options, report) }
            return await second.run(account, options, report)
        })
        manager.start(account: account())
        await fulfillment(of: [firstStarted], timeout: 1)
        let oldExpiration = background.expiration
        manager.accountDidChange(to: "41")
        XCTAssertTrue(manager.start(account: account("41")))
        await fulfillment(of: [secondStarted], timeout: 1)
        oldExpiration?()
        first.publishSuccess()
        XCTAssertTrue(manager.isRunning)
        XCTAssertEqual(manager.progress?.successCount, 1)
        XCTAssertNil(manager.completionToast)
        first.complete(success: true)
        background.didEnd = { ended.fulfill() }
        second.complete(success: true)
        await fulfillment(of: [ended], timeout: 1)
        XCTAssertEqual(background.ended.count, 2)
        XCTAssertTrue(manager.completionToast?.succeeded == true)
    }

    func testSuccessfulCompletionRecordsExpectedAccountAndFinishingDate() async {
        let ended = expectation(description: "successful run ends")
        let background = SignBackgroundProbe()
        background.didEnd = { ended.fulfill() }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        var recordedUID: String?
        var recordedDate: Date?
        let manager = SignInManager(backgroundTasks: background.client, now: { date }, runner: { _, _, report in
            report(.init(total: 0, finished: true))
            return true
        })
        manager.start(account: account(), onSuccess: { uid, date in
            recordedUID = uid
            recordedDate = date
        })
        await fulfillment(of: [ended], timeout: 1)
        XCTAssertEqual(recordedUID, "40")
        XCTAssertEqual(recordedDate, date)
        XCTAssertEqual(manager.resultText, "签到结束：成功 0 / 跳过 0 / 失败 0")
    }

    func testAutoScheduleUsesCompleteDateAndConfiguredTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day,
                                                             hour: hour, minute: minute)))
        }
        let now = try date(2026, 11, 27, 9)
        XCTAssertFalse(SignInSchedule.isDue(enabled: false, time: "09:00", lastSuccess: nil, now: now, calendar: calendar))
        XCTAssertFalse(SignInSchedule.isDue(enabled: true, time: "09:01", lastSuccess: nil, now: now, calendar: calendar))
        XCTAssertTrue(SignInSchedule.isDue(enabled: true, time: "09:00", lastSuccess: nil, now: now, calendar: calendar))
        XCTAssertFalse(SignInSchedule.isDue(enabled: true, time: "09:00", lastSuccess: try date(2026, 11, 27, 0), now: now, calendar: calendar))
        XCTAssertTrue(SignInSchedule.isDue(enabled: true, time: "09:00", lastSuccess: try date(2026, 10, 27, 9), now: now, calendar: calendar))
        XCTAssertTrue(SignInSchedule.isDue(enabled: true, time: "99:99", lastSuccess: nil, now: now, calendar: calendar))
    }

    func testSuccessHistoryIsScopedToAccount() {
        let suite = "com.tieba.arc.tests.sign-history.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        SignInHistory(defaults: defaults).recordSuccess(for: "40", at: date)
        let reopened = SignInHistory(defaults: defaults)
        XCTAssertEqual(reopened.lastSuccess(for: "40"), date)
        XCTAssertNil(reopened.lastSuccess(for: "41"))
    }
}

@MainActor
private final class SignBackgroundProbe {
    var beginCount = 0
    var ended: [UIBackgroundTaskIdentifier] = []
    var expiration: (@MainActor () -> Void)?
    var didEnd: (() -> Void)?

    var client: SignInManager.BackgroundTaskClient {
        .init(begin: { expiration in
            self.beginCount += 1
            self.expiration = expiration
            return UIBackgroundTaskIdentifier(rawValue: self.beginCount)
        }, end: { id in
            self.ended.append(id)
            self.didEnd?()
        })
    }
}

@MainActor
private final class SignOperationGate {
    private let started: XCTestExpectation
    private let cancelled: XCTestExpectation?
    private var continuation: CheckedContinuation<Bool, Never>?
    private var report: (@MainActor (OKSigner.SignProgress) -> Void)?

    init(started: XCTestExpectation, cancelled: XCTestExpectation? = nil) {
        self.started = started
        self.cancelled = cancelled
    }

    func run(_ account: Account, _ options: SignInManager.Options,
             _ report: @escaping @MainActor (OKSigner.SignProgress) -> Void) async -> Bool {
        self.report = report
        report(.init(total: 2, signedCount: 1, successCount: 1, skippedCount: 3, stage: "正在签到"))
        let cancelled = cancelled
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                started.fulfill()
            }
        } onCancel: { cancelled?.fulfill() }
    }

    func publishSuccess() {
        report?(.init(total: 2, signedCount: 2, successCount: 2, skippedCount: 3, finished: true))
    }

    func complete(success: Bool) {
        if success { publishSuccess() }
        continuation?.resume(returning: success)
        continuation = nil
    }
}
