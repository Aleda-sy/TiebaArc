import AVFoundation

@MainActor
protocol TiebaAudioSessionControlling: AnyObject {
    func setCategory(_ category: AVAudioSession.Category,
                     mode: AVAudioSession.Mode,
                     options: AVAudioSession.CategoryOptions) throws
    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws
}

extension AVAudioSession: TiebaAudioSessionControlling {}

/// Coordinates the process-wide AVAudioSession shared by in-app video and sign-in keepalive.
@MainActor
final class TiebaAudioSessionCoordinator {
    struct Participant: Hashable {
        enum Role: Hashable {
            case video
            case signInKeepAlive
        }

        let role: Role
        private let token = UUID()

        static func video() -> Self { .init(role: .video) }
        static func signInKeepAlive() -> Self { .init(role: .signInKeepAlive) }
    }

    static let shared = TiebaAudioSessionCoordinator(session: AVAudioSession.sharedInstance())

    private let session: any TiebaAudioSessionControlling
    private var participants: Set<Participant> = []
    private var failureHandlers: [Participant: @MainActor (Error) -> Void] = [:]

    init(session: any TiebaAudioSessionControlling) {
        self.session = session
    }

    func acquire(_ participant: Participant,
                 onFailure: @escaping @MainActor (Error) -> Void = { _ in }) throws {
        let inserted = participants.insert(participant).inserted
        if inserted { failureHandlers[participant] = onFailure }
        do {
            try applyCurrentPolicy()
        } catch let acquisitionError {
            var reportedError = acquisitionError
            if inserted {
                participants.remove(participant)
                failureHandlers[participant] = nil
                do {
                    if participants.isEmpty {
                        try session.setActive(false, options: .notifyOthersOnDeactivation)
                    } else {
                        try applyCurrentPolicy()
                    }
                } catch {
                    reportedError = error
                    let handlers = Array(failureHandlers.values)
                    for handler in handlers { handler(error) }
                }
            }
            throw reportedError
        }
    }

    func release(_ participant: Participant) throws {
        guard participants.remove(participant) != nil else { return }
        failureHandlers[participant] = nil
        do {
            if participants.isEmpty {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            } else {
                try applyCurrentPolicy()
            }
        } catch {
            let handlers = Array(failureHandlers.values)
            for handler in handlers { handler(error) }
            throw error
        }
    }

    private func applyCurrentPolicy() throws {
        if participants.contains(where: { $0.role == .video }) {
            try session.setCategory(.playback, mode: .moviePlayback, options: [])
        } else {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        }
        try session.setActive(true, options: [])
    }
}
