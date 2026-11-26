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

    private(set) var isRunning = false
    private(set) var progress: OKSigner.SignProgress?
    private(set) var resultText: String?
    private(set) var completionToast: CompletionToast?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runID: UUID?
    @ObservationIgnored private var accountUID: String?
    @ObservationIgnored private var backgroundTaskID = UIBackgroundTaskIdentifier.invalid
    private let backgroundTasks: BackgroundTaskClient
    private let now: () -> Date
    private let runner: Runner

    init(backgroundTasks: BackgroundTaskClient? = nil, now: @escaping () -> Date = Date.init,
         runner: Runner? = nil) {
        self.backgroundTasks = backgroundTasks ?? .live
        self.now = now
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
        guard !isRunning else { return false }
        let id = UUID()
        runID = id
        accountUID = account.uid
        isRunning = true
        progress = .init(total: 0, stage: "正在检查登录信息…")
        resultText = nil
        completionToast = nil

        let assertion = backgroundTasks.begin { [weak self] in
            guard let self, self.runID == id else { return }
            self.stop(reason: .backgroundExpired)
        }
        // An injected or system expiration can arrive while acquiring the assertion.
        guard runID == id else {
            if assertion != .invalid { backgroundTasks.end(assertion) }
            return true
        }
        backgroundTaskID = assertion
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
                self.progress = value
            }
            guard runID == id else { return }
            finish(succeeded: succeeded)
            if succeeded { onSuccess?(account.uid, now()) }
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
        case manual, accountChanged, backgroundExpired

        var message: String {
            switch self {
            case .manual: return "签到已停止"
            case .accountChanged: return "当前账号已切换或退出，签到已停止"
            case .backgroundExpired: return "后台执行时间已用完，签到已停止，可重新开始完成剩余贴吧"
            }
        }
    }

    private func stop(reason: StopReason) {
        guard isRunning else { return }
        let activeTask = task
        var value = progress ?? .init(total: 0)
        value.errorText = reason.message
        value.finished = true
        progress = value
        finish(succeeded: false)
        activeTask?.cancel()
    }

    private func finish(succeeded: Bool) {
        var value = progress ?? .init(total: 0)
        value.finished = true
        progress = value
        let summary = "签到结束：成功 \(value.successCount) / 跳过 \(value.skippedCount) / 失败 \(value.failureCount)"
        let detail = value.errorText ?? (succeeded ? nil : "签到未完成，请稍后重试")
        let text = detail.map { "\(summary)\n\($0)" } ?? summary
        resultText = text
        completionToast = .init(message: text, succeeded: succeeded)
        runID = nil
        accountUID = nil
        task = nil
        isRunning = false
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        let id = backgroundTaskID
        backgroundTaskID = .invalid
        if id != .invalid { backgroundTasks.end(id) }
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
        #if DEBUG
        if P34ScenarioURLProtocol.enabled {
            self.defaults = UserDefaults(suiteName: "com.tieba.arc.offline-acceptance")!
            return
        }
        #endif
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
