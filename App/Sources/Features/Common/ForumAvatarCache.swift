import Foundation

/// Bounded, process-local metadata; never adds disk I/O to navigation or rendering.
@MainActor
final class ForumAvatarCache {
    static let shared = ForumAvatarCache()
    private var urls: [String: URL] = [:]
    private var order: [String] = []

    func url(for name: String) -> URL? { urls[key(name)] }

    func remember(name: String, avatar: String) {
        let name = key(name)
        guard !name.isEmpty, let url = tiebaImageURL(avatar), urls[name] != url else { return }
        urls[name] = url
        order.removeAll { $0 == name }
        order.append(name)
        if order.count > 128 { urls.removeValue(forKey: order.removeFirst()) }
    }

    private func key(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
}
