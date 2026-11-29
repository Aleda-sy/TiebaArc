import SwiftUI
import UIKit
import XCTest
@testable import TiebaArc

@MainActor
final class P50BackgroundAndLayoutTests: XCTestCase {
    private func account(_ uid: String = "50") -> Account {
        Account(uid: uid, name: "P50 签到", portrait: "", bduss: "bduss",
                stoken: "stoken", tbs: "tbs", zid: "", cookie: "")
    }

    func testRegularColumnSettingsPresentationCoversPhoneDuoAndRegularLayouts() {
        let phone = RegularColumnSettingsPresentation.resolve(
            horizontalSizeClass: .compact,
            hasObservedRegularLayout: false
        )
        XCTAssertEqual(phone, .hidden)
        XCTAssertFalse(phone.showsOptions)

        let foldedDuo = RegularColumnSettingsPresentation.resolve(
            horizontalSizeClass: .compact,
            hasObservedRegularLayout: true
        )
        XCTAssertEqual(foldedDuo, .compactPreviouslyRegular)
        XCTAssertTrue(foldedDuo.showsOptions)
        XCTAssertEqual(foldedDuo.title(for: .landscape), "横屏列表栏数（展开时）")
        XCTAssertEqual(foldedDuo.title(for: .portrait), "竖屏列表栏数（展开时）")

        let expanded = RegularColumnSettingsPresentation.resolve(
            horizontalSizeClass: .regular,
            hasObservedRegularLayout: false
        )
        XCTAssertEqual(expanded, .regular)
        XCTAssertTrue(expanded.showsOptions)
        XCTAssertEqual(expanded.title(for: .landscape), "横屏列表栏数")
        XCTAssertEqual(expanded.title(for: .portrait), "竖屏列表栏数")
        XCTAssertEqual(
            RegularColumnSettingsPresentation.resolve(
                horizontalSizeClass: nil,
                hasObservedRegularLayout: true
            ),
            .hidden
        )
    }

    func testObservedRegularLayoutPreferencePersists() throws {
        let suite = "com.tieba.arc.tests.p50.observed-regular.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let initial = AppPreferences(defaults: defaults)
        XCTAssertFalse(initial.hasObservedRegularLayout)
        initial.hasObservedRegularLayout = true
        XCTAssertTrue(AppPreferences(defaults: defaults).hasObservedRegularLayout)
    }

    func testContinuedProcessingProgressSnapshotReflectsCurrentSignProgress() {
        let snapshot = SignInBackgroundProgress(progress: .init(
            total: 12,
            signedCount: 4,
            successCount: 4,
            stage: "正在签第 5/12 个吧：摄影日常"
        ))

        XCTAssertEqual(snapshot.title, "TiebaArc 一键签到")
        XCTAssertEqual(snapshot.totalUnitCount, 12)
        XCTAssertEqual(snapshot.completedUnitCount, 4)
        XCTAssertEqual(snapshot.subtitle, "正在签第 5/12 个吧：摄影日常 · 已处理 4/12")

        let preparing = SignInBackgroundProgress(progress: .init(total: 0, stage: "正在检查登录信息…"))
        XCTAssertEqual(preparing.totalUnitCount, -1)
        XCTAssertEqual(preparing.completedUnitCount, 0)
        XCTAssertEqual(preparing.subtitle, "正在检查登录信息…")
    }

    @available(iOS 26.0, *)
    func testContinuedProcessingRegistersAndSubmitsSameUniqueConcreteIdentifiers() throws {
        let scheduler = P50ContinuedSchedulerProbe()
        let backend = LiveSignInContinuedProcessingBackend(scheduler: scheduler)

        let first = try backend.begin(
            title: "TiebaArc 一键签到",
            subtitle: "第一次",
            onExpiration: {},
            onAttached: {}
        )
        first.finish(success: false)
        let second = try backend.begin(
            title: "TiebaArc 一键签到",
            subtitle: "第二次",
            onExpiration: {},
            onAttached: {}
        )
        second.finish(success: false)

        XCTAssertEqual(scheduler.registeredIdentifiers, scheduler.submittedIdentifiers)
        XCTAssertEqual(Set(scheduler.registeredIdentifiers).count, 2)
        for identifier in scheduler.registeredIdentifiers {
            XCTAssertTrue(identifier.hasPrefix("com.tieba.arc.signin.continued."))
            XCTAssertFalse(identifier.contains("*"))
            XCTAssertLessThanOrEqual(identifier.count, 128)
        }
    }

    @available(iOS 26.0, *)
    func testContinuedProcessingTaskReceivesProgressAndExpiration() async throws {
        let scheduler = P50ContinuedSchedulerProbe()
        let backend = LiveSignInContinuedProcessingBackend(scheduler: scheduler)
        let expired = expectation(description: "continued task expires")
        let lease = try backend.begin(
            title: "TiebaArc 一键签到",
            subtitle: "正在准备签到",
            onExpiration: { expired.fulfill() },
            onAttached: {}
        )
        let task = P50ContinuedTaskProbe(identifier: try XCTUnwrap(scheduler.registeredIdentifiers.first))
        scheduler.deliver(task)

        let snapshot = SignInBackgroundProgress(progress: .init(
            total: 10,
            signedCount: 6,
            successCount: 6,
            stage: "正在签第 7/10 个吧"
        ))
        lease.update(snapshot)
        XCTAssertEqual(task.progress.totalUnitCount, 10)
        XCTAssertEqual(task.progress.completedUnitCount, 6)
        XCTAssertEqual(task.latestTitle, "TiebaArc 一键签到")
        XCTAssertEqual(task.latestSubtitle, "正在签第 7/10 个吧 · 已处理 6/10")

        task.triggerExpiration()
        await fulfillment(of: [expired], timeout: 1)
        lease.finish(success: false)
        XCTAssertEqual(task.completions, [false])
    }

    func testContinuedProcessingSuccessUpdatesProgressAndCompletesOnce() {
        let continued = P50ContinuedBackendProbe()
        let legacy = P50LegacyBackgroundProbe()
        let controller = SignInBackgroundExecutionController(
            continuedProcessing: continued,
            legacy: legacy.client
        )
        let lease = controller.begin(
            onContinuedExpiration: {},
            onLegacyExpiration: {}
        )

        XCTAssertEqual(lease.backend, .continuedProcessing)
        let snapshot = SignInBackgroundProgress(progress: .init(
            total: 8,
            signedCount: 3,
            successCount: 3,
            stage: "正在签第 4/8 个吧"
        ))
        lease.update(snapshot)
        lease.finish(success: true)
        lease.finish(success: false)

        XCTAssertEqual(continued.latestLease?.updates, [snapshot])
        XCTAssertEqual(continued.latestLease?.completions, [true])
        XCTAssertEqual(legacy.beginCount, 1)
        XCTAssertEqual(legacy.ended, [UIBackgroundTaskIdentifier(rawValue: 1)])
    }

    func testContinuedProcessingSubmissionFailureFallsBackToLegacyTask() {
        let continued = P50ContinuedBackendProbe()
        continued.failure = P50TestError.submission
        let legacy = P50LegacyBackgroundProbe()
        let controller = SignInBackgroundExecutionController(
            continuedProcessing: continued,
            legacy: legacy.client
        )
        let lease = controller.begin(
            onContinuedExpiration: {},
            onLegacyExpiration: {}
        )

        XCTAssertEqual(lease.backend, .legacy)
        XCTAssertEqual(continued.beginCount, 1)
        XCTAssertEqual(legacy.beginCount, 1)
        lease.finish(success: false)
        XCTAssertEqual(legacy.ended, [UIBackgroundTaskIdentifier(rawValue: 1)])
    }

    func testUnavailableContinuedProcessingFallsBackToLegacyTask() {
        let continued = P50ContinuedBackendProbe()
        continued.isAvailable = false
        let legacy = P50LegacyBackgroundProbe()
        let controller = SignInBackgroundExecutionController(
            continuedProcessing: continued,
            legacy: legacy.client
        )
        let lease = controller.begin(
            onContinuedExpiration: {},
            onLegacyExpiration: {}
        )

        XCTAssertEqual(lease.backend, .legacy)
        XCTAssertEqual(continued.beginCount, 0)
        XCTAssertEqual(legacy.beginCount, 1)
    }

    func testContinuedProcessingReleasesLegacyProtectionOnlyWhenTaskAttaches() {
        let continued = P50ContinuedBackendProbe()
        continued.attachesOnBegin = false
        let legacy = P50LegacyBackgroundProbe()
        let controller = SignInBackgroundExecutionController(
            continuedProcessing: continued,
            legacy: legacy.client
        )
        let lease = controller.begin(
            onContinuedExpiration: {},
            onLegacyExpiration: {}
        )

        XCTAssertEqual(legacy.beginCount, 1)
        XCTAssertTrue(legacy.ended.isEmpty)
        continued.latestLease?.attach()
        XCTAssertEqual(legacy.ended, [UIBackgroundTaskIdentifier(rawValue: 1)])
        lease.finish(success: true)
    }

    func testContinuedProcessingExpirationStopsSignerAndDispatchesInterruptionNotice() async {
        let continued = P50ContinuedBackendProbe()
        let legacy = P50LegacyBackgroundProbe()
        let controller = SignInBackgroundExecutionController(
            continuedProcessing: continued,
            legacy: legacy.client
        )
        let started = expectation(description: "signer starts")
        let progressed = expectation(description: "signer reports progress")
        let notified = expectation(description: "interruption notification dispatched")
        var payload: (message: String, succeeded: Bool)?
        let manager = SignInManager(
            backgroundExecution: controller,
            completionNotifier: { message, succeeded in
                payload = (message, succeeded)
                notified.fulfill()
            },
            stallTimeout: .seconds(5),
            runner: { _, _, report in
                started.fulfill()
                report(.init(total: 12, signedCount: 3, successCount: 3,
                             stage: "正在签第 4/12 个吧"))
                progressed.fulfill()
                try? await Task.sleep(for: .seconds(10))
                return false
            }
        )

        manager.start(account: account())
        await fulfillment(of: [started, progressed], timeout: 1)
        continued.latestLease?.expire()
        await fulfillment(of: [notified], timeout: 1)

        XCTAssertFalse(manager.isRunning)
        XCTAssertTrue(manager.resultText?.contains("后台签到已中止，已处理 3/12") == true)
        XCTAssertEqual(continued.latestLease?.completions, [false])
        XCTAssertEqual(payload?.succeeded, false)
        XCTAssertEqual(legacy.beginCount, 1)
    }
}

private enum P50TestError: Error {
    case submission
}

@MainActor
private final class P50ContinuedBackendProbe: SignInContinuedProcessingBackend {
    var isAvailable = true
    var failure: Error?
    var attachesOnBegin = true
    private(set) var beginCount = 0
    private(set) var leases: [P50ContinuedLeaseProbe] = []

    var latestLease: P50ContinuedLeaseProbe? { leases.last }

    func begin(title: String, subtitle: String,
               onExpiration: @escaping @MainActor () -> Void,
               onAttached: @escaping @MainActor () -> Void) throws -> any SignInContinuedProcessingLease {
        beginCount += 1
        if let failure { throw failure }
        let lease = P50ContinuedLeaseProbe(onExpiration: onExpiration, onAttached: onAttached)
        leases.append(lease)
        if attachesOnBegin { onAttached() }
        return lease
    }
}

@MainActor
private final class P50ContinuedLeaseProbe: SignInContinuedProcessingLease {
    private let onExpiration: @MainActor () -> Void
    private let onAttached: @MainActor () -> Void
    private(set) var updates: [SignInBackgroundProgress] = []
    private(set) var completions: [Bool] = []

    init(onExpiration: @escaping @MainActor () -> Void,
         onAttached: @escaping @MainActor () -> Void) {
        self.onExpiration = onExpiration
        self.onAttached = onAttached
    }

    func update(_ snapshot: SignInBackgroundProgress) {
        updates.append(snapshot)
    }

    func finish(success: Bool) {
        completions.append(success)
    }

    func expire() {
        onExpiration()
    }

    func attach() {
        onAttached()
    }
}

@MainActor
private final class P50LegacyBackgroundProbe {
    private(set) var beginCount = 0
    private(set) var ended: [UIBackgroundTaskIdentifier] = []

    var client: SignInManager.BackgroundTaskClient {
        .init(begin: { _ in
            self.beginCount += 1
            return UIBackgroundTaskIdentifier(rawValue: self.beginCount)
        }, end: { id in
            self.ended.append(id)
        })
    }
}

@MainActor
private final class P50ContinuedSchedulerProbe: SignInContinuedProcessingScheduler {
    private(set) var registeredIdentifiers: [String] = []
    private(set) var submittedIdentifiers: [String] = []
    private(set) var cancelledIdentifiers: [String] = []
    private var launchHandler: (@MainActor (any SignInContinuedProcessingTask) -> Void)?

    func register(identifier: String,
                  launchHandler: @escaping @MainActor (any SignInContinuedProcessingTask) -> Void) -> Bool {
        registeredIdentifiers.append(identifier)
        self.launchHandler = launchHandler
        return true
    }

    func submit(identifier: String, title: String, subtitle: String) throws {
        submittedIdentifiers.append(identifier)
    }

    func cancel(identifier: String) {
        cancelledIdentifiers.append(identifier)
    }

    func deliver(_ task: any SignInContinuedProcessingTask) {
        launchHandler?(task)
    }
}

@MainActor
private final class P50ContinuedTaskProbe: SignInContinuedProcessingTask {
    let identifier: String
    let progress = Progress(totalUnitCount: 1)
    private(set) var latestTitle = ""
    private(set) var latestSubtitle = ""
    private(set) var completions: [Bool] = []
    private var expirationHandler: (@MainActor () -> Void)?

    init(identifier: String) {
        self.identifier = identifier
    }

    func updateTitle(_ title: String, subtitle: String) {
        latestTitle = title
        latestSubtitle = subtitle
    }

    func setExpirationHandler(_ handler: @escaping @MainActor () -> Void) {
        expirationHandler = handler
    }

    func setTaskCompleted(success: Bool) {
        completions.append(success)
    }

    func triggerExpiration() {
        expirationHandler?()
    }
}
