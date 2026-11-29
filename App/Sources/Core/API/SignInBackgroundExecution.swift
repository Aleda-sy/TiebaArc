import BackgroundTasks
import Foundation
import UIKit

struct SignInBackgroundProgress: Equatable {
    let title: String
    let subtitle: String
    let completedUnitCount: Int64
    let totalUnitCount: Int64

    init(progress: OKSigner.SignProgress) {
        let total = max(0, progress.total)
        let completed = min(max(0, progress.signedCount), total)
        let stage = progress.stage.trimmingCharacters(in: .whitespacesAndNewlines)
        title = "TiebaArc 一键签到"
        totalUnitCount = total > 0 ? Int64(total) : -1
        completedUnitCount = Int64(completed)
        if total > 0 {
            subtitle = "\(stage.isEmpty ? "正在签到" : stage) · 已处理 \(completed)/\(total)"
        } else {
            subtitle = stage.isEmpty ? "正在准备签到" : stage
        }
    }
}

@MainActor
protocol SignInContinuedProcessingLease: AnyObject {
    func update(_ snapshot: SignInBackgroundProgress)
    func finish(success: Bool)
}

@MainActor
protocol SignInContinuedProcessingBackend {
    var isAvailable: Bool { get }
    func begin(title: String, subtitle: String,
               onExpiration: @escaping @MainActor () -> Void,
               onAttached: @escaping @MainActor () -> Void) throws -> any SignInContinuedProcessingLease
}

@MainActor
protocol SignInContinuedProcessingTask: AnyObject {
    var identifier: String { get }
    var progress: Progress { get }
    func updateTitle(_ title: String, subtitle: String)
    func setExpirationHandler(_ handler: @escaping @MainActor () -> Void)
    func setTaskCompleted(success: Bool)
}

@MainActor
protocol SignInContinuedProcessingScheduler {
    func register(identifier: String,
                  launchHandler: @escaping @MainActor (any SignInContinuedProcessingTask) -> Void) -> Bool
    func submit(identifier: String, title: String, subtitle: String) throws
    func cancel(identifier: String)
}

@MainActor
final class SignInBackgroundExecutionLease {
    enum Backend: Equatable {
        case continuedProcessing
        case legacy
        case unavailable
    }

    fileprivate enum Storage {
        case continued(any SignInContinuedProcessingLease)
        case legacy(UIBackgroundTaskIdentifier, SignInManager.BackgroundTaskClient)
        case unavailable
    }

    private var storage: Storage
    private let onExpiration: @MainActor () -> Void
    private let onFinish: (@MainActor () -> Void)?
    private(set) var isFinished = false

    var backend: Backend {
        switch storage {
        case .continued: return .continuedProcessing
        case .legacy: return .legacy
        case .unavailable: return .unavailable
        }
    }

    fileprivate init(storage: Storage, onExpiration: @escaping @MainActor () -> Void,
                     onFinish: (@MainActor () -> Void)? = nil) {
        self.storage = storage
        self.onExpiration = onExpiration
        self.onFinish = onFinish
    }

    func update(_ snapshot: SignInBackgroundProgress) {
        guard !isFinished, case .continued(let lease) = storage else { return }
        lease.update(snapshot)
    }

    func expire() {
        guard !isFinished else { return }
        onExpiration()
        if !isFinished { finish(success: false) }
    }

    func finish(success: Bool) {
        guard !isFinished else { return }
        isFinished = true
        switch storage {
        case .continued(let lease):
            lease.finish(success: success)
        case .legacy(let identifier, let client):
            if identifier != .invalid { client.end(identifier) }
        case .unavailable:
            break
        }
        storage = .unavailable
        onFinish?()
    }
}

@MainActor
final class SignInBackgroundExecutionController {
    private let continuedProcessing: (any SignInContinuedProcessingBackend)?
    private let legacy: SignInManager.BackgroundTaskClient

    init(continuedProcessing: (any SignInContinuedProcessingBackend)?,
         legacy: SignInManager.BackgroundTaskClient) {
        self.continuedProcessing = continuedProcessing
        self.legacy = legacy
    }

    static func live(legacy: SignInManager.BackgroundTaskClient) -> SignInBackgroundExecutionController {
        if #available(iOS 26, *) {
            return SignInBackgroundExecutionController(
                continuedProcessing: LiveSignInContinuedProcessingBackend.shared,
                legacy: legacy
            )
        }
        return SignInBackgroundExecutionController(continuedProcessing: nil, legacy: legacy)
    }

    func begin(onContinuedExpiration: @escaping @MainActor () -> Void,
               onLegacyExpiration: @escaping @MainActor () -> Void) -> SignInBackgroundExecutionLease {
        let relay = SignInBackgroundExpiryRelay()
        let legacyIdentifier = legacy.begin {
            relay.fire()
        }
        let protection = SignInBackgroundLegacyProtection(
            identifier: legacyIdentifier,
            client: legacy
        )

        if let continuedProcessing, continuedProcessing.isAvailable {
            do {
                let lease = try continuedProcessing.begin(
                    title: "TiebaArc 一键签到",
                    subtitle: "正在准备签到",
                    onExpiration: { relay.fire() },
                    onAttached: { protection.end() }
                )
                let executionLease = SignInBackgroundExecutionLease(
                    storage: .continued(lease),
                    onExpiration: onContinuedExpiration,
                    onFinish: { protection.end() }
                )
                relay.attach(executionLease)
                return executionLease
            } catch {
                // The system can reject continued processing on Simulator, under load,
                // or when background launches are disabled. Keep the existing fallback.
            }
        }

        let executionLease = SignInBackgroundExecutionLease(
            storage: .legacy(legacyIdentifier, legacy),
            onExpiration: onLegacyExpiration
        )
        relay.attach(executionLease)
        return executionLease
    }
}

@MainActor
private final class SignInBackgroundLegacyProtection {
    private let identifier: UIBackgroundTaskIdentifier
    private let client: SignInManager.BackgroundTaskClient
    private var ended = false

    init(identifier: UIBackgroundTaskIdentifier, client: SignInManager.BackgroundTaskClient) {
        self.identifier = identifier
        self.client = client
    }

    func end() {
        guard !ended else { return }
        ended = true
        if identifier != .invalid { client.end(identifier) }
    }
}

@MainActor
private final class SignInBackgroundExpiryRelay {
    private weak var lease: SignInBackgroundExecutionLease?
    private var firedBeforeAttach = false

    func attach(_ lease: SignInBackgroundExecutionLease) {
        self.lease = lease
        if firedBeforeAttach {
            firedBeforeAttach = false
            lease.expire()
        }
    }

    func fire() {
        guard let lease else {
            firedBeforeAttach = true
            return
        }
        lease.expire()
    }
}

@available(iOS 26.0, *)
@MainActor
final class LiveSignInContinuedProcessingBackend: SignInContinuedProcessingBackend {
    static let shared = LiveSignInContinuedProcessingBackend()
    static let identifierPrefix = "com.tieba.arc.signin.continued"

    private final class Run {
        let expiration: @MainActor () -> Void
        let attached: @MainActor () -> Void
        var task: (any SignInContinuedProcessingTask)?
        var latestProgress: SignInBackgroundProgress?
        var completed = false
        var reportedAttachment = false

        init(expiration: @escaping @MainActor () -> Void,
             attached: @escaping @MainActor () -> Void) {
            self.expiration = expiration
            self.attached = attached
        }
    }

    private let scheduler: any SignInContinuedProcessingScheduler
    private var runs: [String: Run] = [:]

    init(scheduler: any SignInContinuedProcessingScheduler) {
        self.scheduler = scheduler
    }

    convenience init() {
        self.init(scheduler: LiveSignInContinuedProcessingScheduler())
    }

    var isAvailable: Bool { true }

    func begin(title: String, subtitle: String,
               onExpiration: @escaping @MainActor () -> Void,
               onAttached: @escaping @MainActor () -> Void) throws -> any SignInContinuedProcessingLease {
        let identifier = Self.makeRequestIdentifier()
        let run = Run(expiration: onExpiration, attached: onAttached)
        run.latestProgress = SignInBackgroundProgress(progress: .init(total: 0, stage: subtitle))
        runs[identifier] = run
        let registered = scheduler.register(identifier: identifier) { [weak self] task in
            self?.attach(task)
        }
        guard registered else {
            runs.removeValue(forKey: identifier)
            throw SignInContinuedProcessingError.unavailable
        }
        do {
            try scheduler.submit(identifier: identifier, title: title, subtitle: subtitle)
        } catch {
            runs.removeValue(forKey: identifier)
            scheduler.cancel(identifier: identifier)
            throw error
        }
        return LiveSignInContinuedProcessingLease(identifier: identifier, backend: self)
    }

    static func makeRequestIdentifier(uuid: UUID = UUID()) -> String {
        // The plist wildcard only permits this pattern. Registration and submission
        // must still use the same unique concrete identifier for each run.
        "\(identifierPrefix).\(uuid.uuidString)"
    }

    fileprivate func update(identifier: String, snapshot: SignInBackgroundProgress) {
        guard let run = runs[identifier], !run.completed else { return }
        run.latestProgress = snapshot
        apply(snapshot, to: run.task)
    }

    fileprivate func finish(identifier: String, success: Bool) {
        guard let run = runs.removeValue(forKey: identifier), !run.completed else { return }
        run.completed = true
        if let task = run.task {
            task.setTaskCompleted(success: success)
        } else {
            scheduler.cancel(identifier: identifier)
        }
    }

    private func attach(_ task: any SignInContinuedProcessingTask) {
        guard let run = runs[task.identifier], !run.completed else {
            task.setTaskCompleted(success: false)
            return
        }
        run.task = task
        runs[task.identifier] = run
        task.setExpirationHandler { [weak self] in
            Task { @MainActor [weak self] in
                guard let self,
                      let run = self.runs[task.identifier],
                      !run.completed else { return }
                run.expiration()
            }
        }
        if let latest = run.latestProgress {
            apply(latest, to: task)
        }
        if !run.reportedAttachment {
            run.reportedAttachment = true
            run.attached()
        }
    }

    private func apply(_ snapshot: SignInBackgroundProgress, to task: (any SignInContinuedProcessingTask)?) {
        guard let task else { return }
        task.progress.totalUnitCount = snapshot.totalUnitCount
        task.progress.completedUnitCount = snapshot.completedUnitCount
        task.updateTitle(snapshot.title, subtitle: snapshot.subtitle)
    }
}

@available(iOS 26.0, *)
@MainActor
private final class LiveSignInContinuedProcessingLease: SignInContinuedProcessingLease {
    private let identifier: String
    private weak var backend: LiveSignInContinuedProcessingBackend?
    private var finished = false

    init(identifier: String, backend: LiveSignInContinuedProcessingBackend) {
        self.identifier = identifier
        self.backend = backend
    }

    func update(_ snapshot: SignInBackgroundProgress) {
        guard !finished else { return }
        backend?.update(identifier: identifier, snapshot: snapshot)
    }

    func finish(success: Bool) {
        guard !finished else { return }
        finished = true
        backend?.finish(identifier: identifier, success: success)
    }
}

@available(iOS 26.0, *)
@MainActor
private struct LiveSignInContinuedProcessingScheduler: SignInContinuedProcessingScheduler {
    func register(identifier: String,
                  launchHandler: @escaping @MainActor (any SignInContinuedProcessingTask) -> Void) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let continued = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let adapter = LiveSignInContinuedProcessingTask(task: continued)
            continued.expirationHandler = {
                adapter.handleSystemExpiration()
            }
            Task { @MainActor in
                launchHandler(adapter)
            }
        }
    }

    func submit(identifier: String, title: String, subtitle: String) throws {
        if #available(iOS 27, *) {
            #if swift(>=6.4)
            Task {
                let request = BGContinuedProcessingTaskRequest(identifier: identifier,
                                                               title: title,
                                                               subtitle: subtitle)
                request.strategy = .fail
                request.requiredResources = []
                try? await BGTaskScheduler.shared.submitTaskRequest(request)
            }
            return
            #endif
        }
        try submitUsingLegacyAPI(identifier: identifier, title: title, subtitle: subtitle)
    }

    @available(iOS, introduced: 26, obsoleted: 27)
    private func submitUsingLegacyAPI(identifier: String, title: String, subtitle: String) throws {
        let request = BGContinuedProcessingTaskRequest(identifier: identifier,
                                                       title: title,
                                                       subtitle: subtitle)
        request.strategy = .fail
        request.requiredResources = []
        try BGTaskScheduler.shared.submit(request)
    }

    func cancel(identifier: String) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }
}

@available(iOS 26.0, *)
@MainActor
private final class LiveSignInContinuedProcessingTask: SignInContinuedProcessingTask, @unchecked Sendable {
    private let state: SignInContinuedTaskExpirationState
    private var expirationHandler: (@MainActor () -> Void)?

    init(task: BGContinuedProcessingTask) {
        state = SignInContinuedTaskExpirationState(task: task)
    }

    var identifier: String { state.task.identifier }
    var progress: Progress { state.task.progress }

    func updateTitle(_ title: String, subtitle: String) {
        state.task.updateTitle(title, subtitle: subtitle)
    }

    func setExpirationHandler(_ handler: @escaping @MainActor () -> Void) {
        expirationHandler = handler
        deliverExpirationIfReady()
    }

    func setTaskCompleted(success: Bool) {
        completeTask(success: success)
    }

    nonisolated func handleSystemExpiration() {
        state.expire()
        Task { @MainActor [weak self] in
            self?.deliverExpirationIfReady()
        }
    }

    private func deliverExpirationIfReady() {
        guard let expirationHandler else { return }
        if state.claimExpirationDelivery() { expirationHandler() }
    }

    private func completeTask(success: Bool) {
        state.complete(success: success)
    }
}

@available(iOS 26.0, *)
private final class SignInContinuedTaskExpirationState: @unchecked Sendable {
    let task: BGContinuedProcessingTask
    private let lock = NSLock()
    private var systemExpired = false
    private var expirationDelivered = false
    private var taskCompleted = false

    init(task: BGContinuedProcessingTask) {
        self.task = task
    }

    func expire() {
        lock.lock()
        systemExpired = true
        let shouldComplete = !taskCompleted
        if shouldComplete { taskCompleted = true }
        lock.unlock()
        if shouldComplete {
            task.setTaskCompleted(success: false)
        }
    }

    func complete(success: Bool) {
        lock.lock()
        let shouldComplete = !taskCompleted
        if shouldComplete { taskCompleted = true }
        lock.unlock()
        if shouldComplete {
            task.setTaskCompleted(success: success)
        }
    }

    func claimExpirationDelivery() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard systemExpired, !expirationDelivered else { return false }
        expirationDelivered = true
        return true
    }
}

private enum SignInContinuedProcessingError: Error {
    case unavailable
}
