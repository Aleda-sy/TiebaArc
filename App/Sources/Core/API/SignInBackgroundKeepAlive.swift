import AVFoundation
import Foundation

@MainActor
protocol SignInBackgroundKeepAliveRuntime: AnyObject {
    func start(onFailure: @escaping @MainActor () -> Void) throws
    func stop() throws
}

/// Owns one optional silent-audio lease for the active sign-in run.
/// Default-off callers never touch AVAudioSession.
@MainActor
final class SignInBackgroundKeepAlive {
    private let makeRuntime: @MainActor () -> any SignInBackgroundKeepAliveRuntime
    private var runtime: (any SignInBackgroundKeepAliveRuntime)?
    private(set) var isActive = false

    init(runtime: (any SignInBackgroundKeepAliveRuntime)? = nil) {
        self.makeRuntime = { runtime ?? LiveSignInBackgroundKeepAliveRuntime() }
    }

    func start(onFailure: @escaping @MainActor () -> Void = {}) throws {
        guard !isActive else { return }
        let runtime = runtime ?? makeRuntime()
        self.runtime = runtime
        do {
            try runtime.start(onFailure: onFailure)
            isActive = true
        } catch {
            try? runtime.stop()
            self.runtime = nil
            throw error
        }
    }

    func stop() throws {
        guard isActive, let runtime else { return }
        isActive = false
        defer { self.runtime = nil }
        try runtime.stop()
    }
}

@MainActor
final class LiveSignInBackgroundKeepAliveRuntime: SignInBackgroundKeepAliveRuntime {
    private let coordinatorProvider: @MainActor () -> TiebaAudioSessionCoordinator
    private var coordinator: TiebaAudioSessionCoordinator?
    private var participant: TiebaAudioSessionCoordinator.Participant?
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var buffer: AVAudioPCMBuffer?
    private var isGraphConfigured = false
    private enum Lifecycle {
        case idle
        case starting
        case running
    }
    private var lifecycle = Lifecycle.idle
    private var startupFailurePending = false
    private var audioSessionIsAcquired = false
    private var onFailure: (@MainActor () -> Void)?
    private var interruptionObserver: NSObjectProtocol?
    private var configurationObserver: NSObjectProtocol?
    private var mediaServicesLostObserver: NSObjectProtocol?
    private var mediaServicesResetObserver: NSObjectProtocol?

    init(coordinatorProvider: @escaping @MainActor () -> TiebaAudioSessionCoordinator = {
        .shared
    }) {
        self.coordinatorProvider = coordinatorProvider
    }

    func start(onFailure: @escaping @MainActor () -> Void) throws {
        guard lifecycle == .idle else { return }
        self.onFailure = onFailure
        do {
            let coordinator = coordinatorProvider()
            let participant = TiebaAudioSessionCoordinator.Participant.signInKeepAlive()
            try coordinator.acquire(participant) { [weak self] _ in
                self?.reportRuntimeFailure()
            }
            self.coordinator = coordinator
            self.participant = participant
            audioSessionIsAcquired = true

            guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44_100),
                  let samples = buffer.floatChannelData else {
                throw SignInBackgroundKeepAliveError.bufferCreationFailed
            }
            buffer.frameLength = 44_100
            samples[0].initialize(repeating: 0, count: Int(buffer.frameLength))

            if !isGraphConfigured {
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                isGraphConfigured = true
            }
            engine.prepare()
            lifecycle = .starting
            installObservers()
            try engine.start()
            player.scheduleBuffer(buffer, at: nil, options: .loops)
            player.play()
            guard engine.isRunning else {
                throw SignInBackgroundKeepAliveError.engineStoppedDuringStartup
            }
            self.buffer = buffer
            lifecycle = .running
            if startupFailurePending {
                throw SignInBackgroundKeepAliveError.engineStoppedDuringStartup
            }
        } catch {
            try? stop()
            throw error
        }
    }

    func stop() throws {
        removeObservers()
        onFailure = nil
        player.stop()
        engine.stop()
        buffer = nil
        var releaseError: Error?
        if audioSessionIsAcquired, let coordinator, let participant {
            do {
                try coordinator.release(participant)
            } catch {
                releaseError = error
            }
            audioSessionIsAcquired = false
        }
        coordinator = nil
        participant = nil
        lifecycle = .idle
        startupFailurePending = false
        if let releaseError { throw releaseError }
    }

    private func installObservers() {
        removeObservers()
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard
                let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                AVAudioSession.InterruptionType(rawValue: raw) == .began
            else { return }
            Task { @MainActor [weak self] in self?.reportRuntimeFailure() }
        }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reportRuntimeFailure() }
        }
        mediaServicesLostObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereLostNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reportRuntimeFailure() }
        }
        mediaServicesResetObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.reportRuntimeFailure() }
        }
    }

    private func removeObservers() {
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
            self.interruptionObserver = nil
        }
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver)
            self.configurationObserver = nil
        }
        if let mediaServicesLostObserver {
            NotificationCenter.default.removeObserver(mediaServicesLostObserver)
            self.mediaServicesLostObserver = nil
        }
        if let mediaServicesResetObserver {
            NotificationCenter.default.removeObserver(mediaServicesResetObserver)
            self.mediaServicesResetObserver = nil
        }
    }

    private func reportRuntimeFailure() {
        guard lifecycle != .idle else { return }
        if lifecycle == .starting {
            startupFailurePending = true
            return
        }
        let callback = onFailure
        callback?()
        if lifecycle == .running { try? stop() }
    }
}

enum SignInBackgroundKeepAliveError: Error {
    case bufferCreationFailed
    case engineStoppedDuringStartup
}
