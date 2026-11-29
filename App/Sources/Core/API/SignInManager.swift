import Foundation
import Observation
import UIKit

/// AppState owns this task, so navigation and sheet dismissal do not stop a run.
@MainActor
@Observable
final class SignInManager {
    struct Options {
        var slowMode = true
        var useMSign = true
        var failAutoStop = true
    }

    struct CompletionToast: Identifiable {
        let id = UUID()
        let message: String
        let succeeded: Bool
    }

    @MainActor struct BackgroundTaskClient {
        var begin: @MainActor (@escaping @MainActor () -> Void) -> UIBackgroundTaskIdentifier
        var end: @MainActor (UIBackgroundTaskIdentifier) -> Void

        static var live: Self {
            Self(begin: { expiration in
                UIApplication.shared.beginBackgroundTask(withName: "TiebaArc.SignIn") {
                    expiration()
                }
            }, end: { UIApplication.shared.endBackgroundTask($0) })
        }
    }

    typealias Runner = @MainActor (
        Account, Options, @escaping @MainActor (OKSigner.SignProgress) -> Void
    ) async -> Bool
    typealias CompletionNotifier = @MainActor (String, Bool) async -> Void

    private(set) var isRunning = false
    private(set) var progress: OKSigner.SignProgress?
    private(set) var resultText: String?
    private(set) var completionToast: CompletionToast?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runID: UUID?
    @ObservationIgnored private var backgroundLeaseID: UUID?
    @ObservationIgnored private var accountUID: String?
    @ObservationIgnored private var backgroundTaskID = UIBackgroundTaskIdentifier.invalid
    @ObservationIgnored private var keepAliveIsActive = false
    @ObservationIgnored private var isFinishing = false
    @ObservationIgnored private var finalizationTask: Task<Void, Never>?
    @ObservationIgnored private var watchdogTask: Task<Void, Never>?
    private let backgroundTasks: BackgroundTaskClient
    private let backgroundKeepAlive: SignInBackgroundKeepAlive
    private let backgroundKeepAliveEnabled: @MainActor () -> Bool
    private let completionNotificationsEnabled: @MainActor () -> Bool
    private let now: () -> Date
    private let completionNotifier: CompletionNotifier
    private let stallTimeout: Duration
    private let runner: Runner

    init(backgroundTasks: BackgroundTaskClient? = nil,
         backgroundKeepAlive: SignInBackgroundKeepAlive? = nil,
         backgroundKeepAliveEnabled: @escaping @MainActor () -> Bool = { false },
         completionNotificationsEnabled: @escaping @MainActor () -> Bool = { false },
         now: @escaping () -> Date = Date.init,
         completionNotifier: CompletionNotifier? = nil,
         stallTimeout: Duration = .seconds(25),
         runner: Runner? = nil) {
        self.backgroundTasks = backgroundTasks ?? .live
        self.backgroundKeepAlive = backgroundKeepAlive ?? SignInBackgroundKeepAlive()
        self.backgroundKeepAliveEnabled = backgroundKeepAliveEnabled
        self.completionNotificationsEnabled = completionNotificationsEnabled
        self.now = now
        self.stallTimeout = stallTimeout
        self.completionNotifier = completionNotifier ?? { message, succeeded in
            await NotifyScheduler.notifySignInCompletion(message: message, succeeded: succeeded)
        }
        self.runner = runner ?? { account, options, onProgress in
            await OKSigner.run(account: account, slowMode: options.slowMode,
                               useMSign: options.useMSign, failAutoStop: options.failAutoStop,
                               onProgress: onProgress)
        }
    }

    /// Returns as soon as the independent task is created; repeat taps join the current state.
    @discardableResult
    func start(account: Account, options: Options = .init(),
               prepareAccount: (@MainActor () async -> Account?)? = nil,
               onSuccess: (@MainActor (String, Date) -> Void)? = nil) -> Bool {
        guard !isRunning, !isFinishing else { return false }
        let id = UUID()
        runID = id
        backgroundLeaseID = id
        accountUID = account.uid
        isRunning = true
        progress = .init(total: 0, stage: "正在检查登录信息…")
        resultText = nil
        completionToast = nil

        if backgroundKeepAliveEnabled() {
            do {
                try backgroundKeepAlive.start { [weak self] in
                    guard let self, self.runID == id else { return }
                    self.stop(reason: .audioKeepAliveFailed)
                }
                keepAliveIsActive = true
            } catch {
                keepAliveIsActive = false
            }
        }

        var assertion = UIBackgroundTaskIdentifier.invalid
        var assertionExpiredBeforeAttach = false
        assertion = backgroundTasks.begin { [weak self] in
            guard let self, self.backgroundLeaseID == id else { return }
            guard assertion != .invalid else {
                assertionExpiredBeforeAttach = true
                return
            }
            self.endBackgroundTask()
            guard !self.keepAliveIsActive else { return }
            self.stop(reason: .backgroundExpired)
        }
        guard runID == id else {
            endBackgroundTask(assertion)
            backgroundLeaseID = nil
            stop(reason: .backgroundExpired)
            return true
        }
        backgroundTaskID = assertion
        if assertionExpiredBeforeAttach {
            endBackgroundTask(assertion)
            if !keepAliveIsActive {
                stop(reason: .backgroundExpired)
                return true
            }
        }
        armWatchdog(id: id)
        task = Task { [self] in
            guard runID == id, !Task.isCancelled else { return }
            let current: Account?
            if let prepareAccount { current = await prepareAccount() }
            else { current = account }
            guard runID == id, !Task.isCancelled else { return }
            guard let current, current.uid == account.uid else {
                stop(reason: .accountChanged)
                return
            }
            let succeeded = await runner(current, options) { [weak self] value in
                guard let self, self.runID == id else { return }
                self.receiveProgress(value, runID: id)
            }
            guard runID == id else { return }
            let completedNormally = progress?.completedNormally == true
            finish(succeeded: succeeded)
            if succeeded || completedNormally { onSuccess?(account.uid, now()) }
        }
        return true
    }

    func stop() { stop(reason: .manual) }

    func accountDidChange(to uid: String?) {
        guard isRunning, accountUID != uid else { return }
        stop(reason: .accountChanged)
    }

    func dismissCompletionToast(id: UUID) {
        guard completionToast?.id == id else { return }
        completionToast = nil
    }

    private enum StopReason {
        case manual, accountChanged, backgroundExpired, audioKeepAliveFailed, stalled

        func message(progress: OKSigner.SignProgress) -> String {
            switch self {
            case .manual:
                return "签到已停止"
            case .accountChanged:
                return "当前账号已切换或退出，签到已停止"
            case .backgroundExpired:
                return "后台执行时间已用完，签到已停止，可重新开始完成剩余贴吧"
            case .audioKeepAliveFailed:
                return "后台静音保活已中断，已处理 \(progress.signedCount)/\(progress.total)，可回到 App 继续剩余贴吧"
            case .stalled:
                return "签到长时间无进度，已停止；请检查网络后重新开始"
            }
        }
    }

    private func stop(reason: StopReason) {
        guard isRunning else { return }
        let activeTask = task
        var value = progress ?? .init(total: 0)
        value.errorText = reason.message(progress: value)
        value.finished = true
        progress = value
        activeTask?.cancel()
        finish(succeeded: false)
    }

    private func finish(succeeded: Bool) {
        guard !isFinishing else { return }
        isFinishing = true
        var value = progress ?? .init(total: 0)
        value.finished = true
        progress = value
        let summary = "签到结束：成功 \(value.successCount) / 跳过 \(value.skippedCount) / 失败 \(value.failureCount)"
        let detail = value.errorText ?? (succeeded ? nil : "签到未完成，请稍后重试")
        let text = detail.map { "\(summary)\n\($0)" } ?? summary
        resultText = text
        completionToast = .init(message: text, succeeded: succeeded)
        watchdogTask?.cancel()
        watchdogTask = nil
        task = nil
        isRunning = false
        runID = nil
        accountUID = nil
        let shouldNotify = completionNotificationsEnabled()
        if shouldNotify {
            finalizationTask = Task { [self] in
                await completionNotifier(text, succeeded)
                releaseBackgroundResources()
            }
        } else {
            releaseBackgroundResources()
        }
    }

    private func releaseBackgroundResources() {
        var cleanupError: Error?
        if backgroundKeepAlive.isActive {
            do {
                try backgroundKeepAlive.stop()
            } catch {
                cleanupError = error
            }
        }
        keepAliveIsActive = false
        endBackgroundTask()
        backgroundLeaseID = nil
        if let cleanupError {
            let message = "签到已结束，但音频会话释放失败：\(cleanupError.localizedDescription)"
            resultText = message
            completionToast = .init(message: message, succeeded: false)
        }
        isFinishing = false
        finalizationTask = nil
    }

    private func receiveProgress(_ value: OKSigner.SignProgress, runID id: UUID) {
        progress = value
        if value.finished {
            watchdogTask?.cancel()
            watchdogTask = nil
        } else {
            armWatchdog(id: id)
        }
    }

    private func armWatchdog(id: UUID) {
        watchdogTask?.cancel()
        let timeout = stallTimeout
        watchdogTask = Task { [weak self] in
            do { try await Task.sleep(for: timeout) } catch { return }
            guard !Task.isCancelled, let self,
                  self.runID == id, self.progress?.finished != true else { return }
            self.stop(reason: .stalled)
        }
    }

    private func endBackgroundTask() {
        endBackgroundTask(backgroundTaskID)
    }

    private func endBackgroundTask(_ id: UIBackgroundTaskIdentifier) {
        guard id != .invalid else { return }
        if backgroundTaskID == id { backgroundTaskID = .invalid }
        backgroundTasks.end(id)
    }
}

enum SignInSchedule {
    static func isDue(enabled: Bool, time: String, lastSuccess: Date?, now: Date,
                      calendar: Calendar = .current) -> Bool {
        guard enabled else { return false }
        if let lastSuccess, calendar.isDate(lastSuccess, inSameDayAs: now) { return false }
        let parts = time.split(separator: ":").compactMap { Int($0) }
        let valid = parts.count == 2 && (0...23).contains(parts[0]) && (0...59).contains(parts[1])
        guard let due = calendar.date(bySettingHour: valid ? parts[0] : 9,
                                      minute: valid ? parts[1] : 0, second: 0, of: now) else { return false }
        return now >= due
    }
}

@MainActor
final class SignInHistory {
    private let defaults: UserDefaults
    private let key = "sign_success_dates_by_uid"

    init(defaults: UserDefaults? = nil) {
        if let defaults { self.defaults = defaults; return }
        self.defaults = .standard
    }

    func lastSuccess(for uid: String) -> Date? {
        (defaults.dictionary(forKey: key) as? [String: Date])?[uid]
    }

    func recordSuccess(for uid: String, at date: Date) {
        var values = defaults.dictionary(forKey: key) as? [String: Date] ?? [:]
        values[uid] = date
        defaults.set(values, forKey: key)
    }
}
