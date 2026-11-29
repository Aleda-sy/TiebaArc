import AVFoundation
import UIKit
import UserNotifications
import XCTest
@testable import TiebaArc

@MainActor
final class P51BackgroundOptionsTests: XCTestCase {
    private func account(_ uid: String = "51") -> Account {
        Account(uid: uid, name: "P51 签到", portrait: "", bduss: "bduss",
                stoken: "stoken", tbs: "tbs", zid: "", cookie: "")
    }

    func testBackgroundOptionsDefaultOffAndPersist() throws {
        let suite = "com.tieba.arc.tests.p51.background-options.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let initial = AppPreferences(defaults: defaults)
        XCTAssertFalse(initial.oksignBackgroundKeepAlive)
        XCTAssertFalse(initial.oksignCompletionNotification)

        initial.oksignBackgroundKeepAlive = true
        initial.oksignCompletionNotification = true

        let restored = AppPreferences(defaults: defaults)
        XCTAssertTrue(restored.oksignBackgroundKeepAlive)
        XCTAssertTrue(restored.oksignCompletionNotification)
    }

    func testKeepAliveDefaultOffLeavesAudioUntouchedAndUsesLegacyAssertion() async {
        let ended = expectation(description: "legacy background assertion ends")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        await fulfillment(of: [ended], timeout: 1)

        XCTAssertEqual(legacy.beginCount, 1)
        XCTAssertEqual(legacy.ended.count, 1)
        XCTAssertEqual(audio.startCount, 0)
        XCTAssertEqual(audio.stopCount, 0)
    }

    func testLiveKeepAliveDefersAudioCoordinatorLookupUntilStart() {
        var lookupCount = 0
        _ = LiveSignInBackgroundKeepAliveRuntime(coordinatorProvider: {
            lookupCount += 1
            return TiebaAudioSessionCoordinator.shared
        })
        XCTAssertEqual(lookupCount, 0)
    }

    func testAudioCoordinatorKeepsSessionActiveUntilLastOwnerLeaves() throws {
        let session = P51AudioSessionProbe()
        let coordinator = TiebaAudioSessionCoordinator(session: session)
        let keepAlive = TiebaAudioSessionCoordinator.Participant.signInKeepAlive()
        let video = TiebaAudioSessionCoordinator.Participant.video()

        try coordinator.acquire(keepAlive)
        XCTAssertEqual(session.lastCategory?.mode, .default)
        XCTAssertEqual(session.lastCategory?.options.contains(.mixWithOthers), true)
        XCTAssertEqual(session.activeCalls, [true])

        try coordinator.acquire(video)
        XCTAssertEqual(session.lastCategory?.mode, .moviePlayback)
        XCTAssertEqual(session.lastCategory?.options.contains(.mixWithOthers), false)

        try coordinator.release(keepAlive)
        XCTAssertEqual(session.activeCalls, [true, true, true])

        try coordinator.release(video)
        XCTAssertEqual(session.activeCalls, [true, true, true, false])
    }

    func testAudioCoordinatorReleaseFailureIsNotSilentlyDiscarded() throws {
        let session = P51AudioSessionProbe()
        let coordinator = TiebaAudioSessionCoordinator(session: session)
        let participant = TiebaAudioSessionCoordinator.Participant.signInKeepAlive()
        try coordinator.acquire(participant)
        session.activeError = P51TestError.audioUnavailable

        XCTAssertThrowsError(try coordinator.release(participant))
    }

    func testAudioCoordinatorPolicyFailureNotifiesRemainingKeepAliveOwner() throws {
        let session = P51AudioSessionProbe()
        let coordinator = TiebaAudioSessionCoordinator(session: session)
        let keepAlive = TiebaAudioSessionCoordinator.Participant.signInKeepAlive()
        let video = TiebaAudioSessionCoordinator.Participant.video()
        var reportedError: Error?
        try coordinator.acquire(keepAlive) { error in reportedError = error }
        try coordinator.acquire(video)
        session.activeError = P51TestError.audioUnavailable

        XCTAssertThrowsError(try coordinator.release(video))
        XCTAssertNotNil(reportedError)
    }

    func testAudioCoordinatorAcquireRollbackFailureNotifiesExistingOwner() throws {
        let session = P51AudioSessionProbe()
        let coordinator = TiebaAudioSessionCoordinator(session: session)
        let keepAlive = TiebaAudioSessionCoordinator.Participant.signInKeepAlive()
        var reportedError: Error?
        try coordinator.acquire(keepAlive) { error in reportedError = error }
        session.categoryError = P51TestError.audioUnavailable

        XCTAssertThrowsError(
            try coordinator.acquire(TiebaAudioSessionCoordinator.Participant.video())
        )
        XCTAssertNotNil(reportedError)
    }

    func testEnabledKeepAliveStartsAndStopsOnCompletion() async {
        let ended = expectation(description: "legacy background assertion ends")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        let keepAlive = SignInBackgroundKeepAlive(runtime: audio)
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: keepAlive,
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, report in
                report(.init(total: 2, signedCount: 2, successCount: 2,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        await fulfillment(of: [ended], timeout: 1)

        XCTAssertEqual(audio.startCount, 1)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertFalse(keepAlive.isActive)
    }

    func testKeepAliveStartFailureDoesNotBlockLegacyBackgroundSignIn() async {
        let ended = expectation(description: "legacy fallback completes")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        audio.startError = P51TestError.audioUnavailable
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        await fulfillment(of: [ended], timeout: 1)

        XCTAssertEqual(audio.startCount, 1)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertEqual(legacy.beginCount, 1)
        XCTAssertEqual(legacy.ended.count, 1)
        XCTAssertTrue(manager.completionToast?.succeeded == true)
    }

    func testLegacyExpirationKeepsSigningAliveWhileSilentAudioOwnsBackgroundTime() async {
        let started = expectation(description: "runner starts")
        let audioEnded = expectation(description: "expired legacy assertion ends")
        let stopped = expectation(description: "manual stop releases audio keepalive")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { audioEnded.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        audio.didStop = { stopped.fulfill() }
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, _ in
                started.fulfill()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(20))
                }
                return false
            }
        )

        manager.start(account: account())
        await fulfillment(of: [started], timeout: 1)
        legacy.expiration?()
        await fulfillment(of: [audioEnded], timeout: 1)

        XCTAssertTrue(manager.isRunning)
        XCTAssertEqual(audio.stopCount, 0)

        manager.stop()
        await fulfillment(of: [stopped], timeout: 1)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertEqual(legacy.ended.count, 1)
    }

    func testExpirationBeforeAssertionAttachIsEndedOnceAfterAttach() async {
        let ended = expectation(description: "pre-attach expiration ends returned assertion")
        let legacy = P51SynchronousExpirationBackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        await fulfillment(of: [ended], timeout: 1)

        XCTAssertEqual(legacy.ended, [UIBackgroundTaskIdentifier(rawValue: 51)])
        XCTAssertEqual(audio.startCount, 1)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertTrue(manager.completionToast?.succeeded == true)
    }

    func testAudioRuntimeFailureStopsSignInAndReleasesBackgroundResources() async {
        let started = expectation(description: "runner starts")
        let ended = expectation(description: "audio failure ends sign-in")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, _ in
                started.fulfill()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(20))
                }
                return false
            }
        )

        manager.start(account: account())
        await fulfillment(of: [started], timeout: 1)
        audio.triggerFailure()
        await fulfillment(of: [ended], timeout: 1)

        XCTAssertFalse(manager.isRunning)
        XCTAssertTrue(manager.resultText?.contains("后台静音保活已中断") == true)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertEqual(legacy.ended.count, 1)
    }

    func testEnabledKeepAliveStopsOnManualStopAndFailure() async {
        let started = expectation(description: "runner starts")
        let stopped = expectation(description: "manual stop releases background task")
        let manualLegacy = P51BackgroundProbe()
        manualLegacy.didEnd = { stopped.fulfill() }
        let manualAudio = P51KeepAliveRuntimeProbe()
        let manualManager = SignInManager(
            backgroundTasks: manualLegacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: manualAudio),
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, _ in
                started.fulfill()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(20))
                }
                return false
            }
        )

        manualManager.start(account: account())
        await fulfillment(of: [started], timeout: 1)
        manualManager.stop()
        await fulfillment(of: [stopped], timeout: 1)
        XCTAssertEqual(manualAudio.startCount, 1)
        XCTAssertEqual(manualAudio.stopCount, 1)

        let failed = expectation(description: "failed runner releases background task")
        let failureLegacy = P51BackgroundProbe()
        failureLegacy.didEnd = { failed.fulfill() }
        let failureAudio = P51KeepAliveRuntimeProbe()
        let failureManager = SignInManager(
            backgroundTasks: failureLegacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: failureAudio),
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, report in
                report(.init(total: 2, signedCount: 1, successCount: 0, failureCount: 1,
                             finished: true, errorText: "测试异常"))
                return false
            }
        )

        failureManager.start(account: account())
        await fulfillment(of: [failed], timeout: 1)
        XCTAssertEqual(failureAudio.startCount, 1)
        XCTAssertEqual(failureAudio.stopCount, 1)
    }

    func testCompletionNotificationDefaultsOffButForegroundToastRemains() async {
        let ended = expectation(description: "background task ends")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        var notificationCount = 0
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            completionNotifier: { _, _ in notificationCount += 1 },
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        await fulfillment(of: [ended], timeout: 1)

        XCTAssertEqual(notificationCount, 0)
        XCTAssertNotNil(manager.completionToast)
    }

    func testCompletionNotificationDispatchesOnlyWhenEnabledAndIsSilent() async {
        let notified = expectation(description: "completion notification dispatched")
        let legacy = P51BackgroundProbe()
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            completionNotificationsEnabled: { true },
            completionNotifier: { _, _ in notified.fulfill() },
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        await fulfillment(of: [notified], timeout: 1)

        let content = NotifyScheduler.signInCompletionContent(
            message: "签到结束：成功 1 / 跳过 0 / 失败 0",
            succeeded: true
        )
        XCTAssertNil(content.sound)
        XCTAssertEqual(content.title, "TiebaArc 一键签到完成")
    }

    func testCompletionNotificationIsEnqueuedBeforeLegacyAssertionEnds() async {
        let enqueued = expectation(description: "notification enqueued")
        let ended = expectation(description: "legacy assertion ends")
        let background = P51BackgroundProbe()
        let audio = P51KeepAliveRuntimeProbe()
        var sequence: [String] = []
        audio.didStop = { sequence.append("audio-stop") }
        let manager = SignInManager(
            backgroundTasks: background.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            backgroundKeepAliveEnabled: { true },
            completionNotificationsEnabled: { true },
            completionNotifier: { _, _ in
                sequence.append("notification")
                await Task.yield()
                enqueued.fulfill()
            },
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )
        background.didEnd = {
            sequence.append("background-end")
            ended.fulfill()
        }

        manager.start(account: account())
        await fulfillment(of: [enqueued, ended], timeout: 1)

        XCTAssertEqual(sequence, ["notification", "audio-stop", "background-end"])
    }

    func testExpirationDuringNotificationWaitEndsAssertionWithoutDroppingAudio() async {
        let notificationStarted = expectation(description: "notification enqueue waits")
        let assertionEnded = expectation(description: "expired assertion ends during finalization")
        let audioStopped = expectation(description: "audio releases after notification completes")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { assertionEnded.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        audio.didStop = { audioStopped.fulfill() }
        var continuation: CheckedContinuation<Void, Never>?
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            backgroundKeepAliveEnabled: { true },
            completionNotificationsEnabled: { true },
            completionNotifier: { _, _ in
                await withCheckedContinuation { continuation = $0 }
            },
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        while continuation == nil { await Task.yield() }
        notificationStarted.fulfill()
        await fulfillment(of: [notificationStarted], timeout: 1)
        legacy.expiration?()
        await fulfillment(of: [assertionEnded], timeout: 1)
        XCTAssertEqual(audio.stopCount, 0)
        XCTAssertEqual(legacy.ended.count, 1)

        continuation?.resume()
        await fulfillment(of: [audioStopped], timeout: 1)
        XCTAssertEqual(audio.stopCount, 1)
        XCTAssertEqual(legacy.ended.count, 1)
    }

    func testDelayedNotificationDoesNotReopenStoppedRunToLateProgressOrSuccess() async {
        let started = expectation(description: "runner starts")
        let notifierStarted = expectation(description: "notification wait starts")
        let ended = expectation(description: "final cleanup ends")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        var runnerContinuation: CheckedContinuation<Bool, Never>?
        var notifierContinuation: CheckedContinuation<Void, Never>?
        var lateReport: (@MainActor (OKSigner.SignProgress) -> Void)?
        var recordedUID: String?
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            completionNotificationsEnabled: { true },
            completionNotifier: { _, _ in
                notifierStarted.fulfill()
                await withCheckedContinuation { notifierContinuation = $0 }
            },
            runner: { _, _, report in
                lateReport = report
                started.fulfill()
                return await withCheckedContinuation { runnerContinuation = $0 }
            }
        )

        manager.start(account: account(), onSuccess: { uid, _ in recordedUID = uid })
        await fulfillment(of: [started], timeout: 1)
        manager.stop()
        let stoppedToastID = manager.completionToast?.id
        await fulfillment(of: [notifierStarted], timeout: 1)

        lateReport?(.init(total: 1, signedCount: 1, successCount: 1,
                          finished: true, completedNormally: true))
        runnerContinuation?.resume(returning: true)
        await Task.yield()

        XCTAssertEqual(manager.completionToast?.id, stoppedToastID)
        XCTAssertTrue(manager.resultText?.contains("签到已停止") == true)
        XCTAssertNil(recordedUID)

        notifierContinuation?.resume()
        await fulfillment(of: [ended], timeout: 1)
        XCTAssertEqual(manager.completionToast?.id, stoppedToastID)
        XCTAssertNil(recordedUID)
    }

    func testKeepAliveReleaseFailureSurfacesInCompletionResult() async {
        let ended = expectation(description: "background assertion ends after cleanup failure")
        let legacy = P51BackgroundProbe()
        legacy.didEnd = { ended.fulfill() }
        let audio = P51KeepAliveRuntimeProbe()
        audio.stopError = P51TestError.audioUnavailable
        let manager = SignInManager(
            backgroundTasks: legacy.client,
            backgroundKeepAlive: SignInBackgroundKeepAlive(runtime: audio),
            backgroundKeepAliveEnabled: { true },
            runner: { _, _, report in
                report(.init(total: 1, signedCount: 1, successCount: 1,
                             finished: true, completedNormally: true))
                return true
            }
        )

        manager.start(account: account())
        await fulfillment(of: [ended], timeout: 1)

        XCTAssertTrue(manager.resultText?.contains("音频会话释放失败") == true)
        XCTAssertEqual(manager.completionToast?.succeeded, false)
    }
}

@MainActor
private final class P51BackgroundProbe {
    private(set) var beginCount = 0
    private(set) var ended: [UIBackgroundTaskIdentifier] = []
    var didEnd: (() -> Void)?
    private(set) var expiration: (@MainActor () -> Void)?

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
private final class P51SynchronousExpirationBackgroundProbe {
    private(set) var ended: [UIBackgroundTaskIdentifier] = []
    var didEnd: (() -> Void)?

    var client: SignInManager.BackgroundTaskClient {
        .init(begin: { expiration in
            let id = UIBackgroundTaskIdentifier(rawValue: 51)
            expiration()
            return id
        }, end: { id in
            self.ended.append(id)
            self.didEnd?()
        })
    }
}

@MainActor
private final class P51KeepAliveRuntimeProbe: SignInBackgroundKeepAliveRuntime {
    private(set) var startCount = 0
    private(set) var stopCount = 0
    var didStop: (() -> Void)?
    var startError: Error?
    var stopError: Error?
    private var onFailure: (@MainActor () -> Void)?

    func start(onFailure: @escaping @MainActor () -> Void) throws {
        startCount += 1
        if let startError { throw startError }
        self.onFailure = onFailure
    }

    func stop() throws {
        stopCount += 1
        onFailure = nil
        didStop?()
        if let stopError { throw stopError }
    }

    func triggerFailure() {
        onFailure?()
    }
}

private enum P51TestError: Error {
    case audioUnavailable
}

@MainActor
private final class P51AudioSessionProbe: TiebaAudioSessionControlling {
    struct CategoryEvent {
        var mode: AVAudioSession.Mode
        var options: AVAudioSession.CategoryOptions
    }

    private(set) var lastCategory: CategoryEvent?
    private(set) var activeCalls: [Bool] = []
    var activeError: Error?
    var categoryError: Error?

    func setCategory(_ category: AVAudioSession.Category,
                     mode: AVAudioSession.Mode,
                     options: AVAudioSession.CategoryOptions) throws {
        if let categoryError { throw categoryError }
        lastCategory = CategoryEvent(mode: mode, options: options)
    }

    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
        if let activeError { throw activeError }
        activeCalls.append(active)
    }
}
