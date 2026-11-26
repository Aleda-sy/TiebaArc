import Foundation
import Observation
import os

/// Shared by rendering and decoding queues; preferences publish only in-memory changes.
final class DisplayNamePolicy: Observable, Sendable {
    static let shared = DisplayNamePolicy()

    private let storage: OSAllocatedUnfairLock<Bool>
    private let observation = ObservationRegistrar()

    init(defaults: UserDefaults = .standard) {
        storage = OSAllocatedUnfairLock(initialState:
            defaults.bool(forKey: "show_both_username_and_nickname"))
    }

    var showBothUsernameAndNickname: Bool {
        observation.access(self, keyPath: \.showBothUsernameAndNickname)
        return storage.withLock { $0 }
    }

    func update(showBothUsernameAndNickname value: Bool) {
        observation.withMutation(of: self, keyPath: \.showBothUsernameAndNickname) {
            storage.withLock { $0 = value }
        }
    }
}
