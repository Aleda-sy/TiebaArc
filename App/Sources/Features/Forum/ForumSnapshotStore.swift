import Foundation
import SwiftProtobuf

struct ForumPageSnapshot: Sendable {
    let response: Tieba_FrsPage_FrsPageResponseData
    let savedAt: Date
}

/// First-screen SWR storage is isolated by account, forum, segment and sorting mode.
@MainActor
final class ForumSnapshotStore {
    struct Key: Hashable, Sendable {
        let uid: String
        let forumName: String
        let isGood: Bool
        let sort: Int

        init(uid: String, forumName: String, isGood: Bool, sort: Int) {
            self.uid = uid
            self.forumName = forumName.trimmingCharacters(in: .whitespacesAndNewlines)
            self.isGood = isGood
            self.sort = sort
        }

        fileprivate var diskKey: TabSnapshotCache.Key {
            let values = [uid.isEmpty ? "guest" : "account:\(uid)", forumName, isGood ? "good" : "latest", String(sort)]
            // Length framing keeps arbitrary forum names from colliding with separators.
            return .init(uid: values.map { "\($0.utf8.count):\($0)" }.joined(), scope: .forums)
        }
    }

    static let shared = ForumSnapshotStore()
    private let cache: TabSnapshotCache
    private var hot: [Key: ForumPageSnapshot] = [:]
    private var recency: [Key] = []
    private static let maximumAge: TimeInterval = 7 * 24 * 60 * 60
    private static let credentialFields: Set<String> = [
        "bduss", "stoken", "tbs", "cookie", "token", "accesstoken", "refreshtoken", "usertoken", "password",
    ]

    init(cache: TabSnapshotCache = TabSnapshotCache(directory: FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ForumSnapshots-v1", isDirectory: true))) {
        self.cache = cache
    }

    func cached(for key: Key) -> ForumPageSnapshot? {
        guard let snapshot = hot[key] else { return nil }
        let age = Date().timeIntervalSince(snapshot.savedAt)
        guard age >= -60, age <= Self.maximumAge else {
            hot[key] = nil
            recency.removeAll { $0 == key }
            return nil
        }
        remember(snapshot, for: key)
        return snapshot
    }

    func restore(for key: Key) async -> ForumPageSnapshot? {
        if let snapshot = cached(for: key) { return snapshot }
        guard let disk = await cache.snapshot(for: key.diskKey) else { return nil }
        // Disk awaits may overlap a network refresh; a new hot screen wins.
        if let current = cached(for: key) { return current }
        guard let response = try? Tieba_FrsPage_FrsPageResponseData(serializedBytes: disk.payload),
              (0...1).contains(response.page.currentPage) else { return nil }
        let snapshot = ForumPageSnapshot(response: response, savedAt: disk.savedAt)
        remember(snapshot, for: key)
        ForumAvatarCache.shared.prewarm(forumPage: response, forumName: key.forumName)
        return snapshot
    }

    func save(_ response: Tieba_FrsPage_FrsPageResponseData, for key: Key, savedAt: Date = Date()) async {
        guard (0...1).contains(response.page.currentPage),
              hot[key].map({ $0.savedAt <= savedAt }) ?? true,
              let display = try? displayResponse(response),
              let bytes = try? display.serializedData(), bytes.count <= 4 * 1024 * 1024 else { return }
        remember(ForumPageSnapshot(response: display, savedAt: savedAt), for: key)
        ForumAvatarCache.shared.prewarm(forumPage: display, forumName: key.forumName)
        await cache.save(bytes, for: key.diskKey, savedAt: savedAt)
    }

    private func displayResponse(_ response: Tieba_FrsPage_FrsPageResponseData) throws -> Tieba_FrsPage_FrsPageResponseData {
        var display = Tieba_FrsPage_FrsPageResponseData()
        if response.hasForum { display.forum = response.forum }
        display.page = response.page
        display.threadList = response.threadList
        display.userList = response.userList
        if response.hasNavTabInfo { display.navTabInfo = response.navTabInfo }
        if let image = ForumHeaderArtwork.serverImage(in: response) {
            var header = Tieba_FrsPage_HeadImgs()
            header.imgURL = image
            display.activityHead.headImgs = [header]
        }
        // JSON excludes unknown wire fields. Known nested user models may carry BDUSS.
        let object = try JSONSerialization.jsonObject(with: display.jsonUTF8Bytes())
        let cleaned = try JSONSerialization.data(withJSONObject: removingCredentials(from: object))
        return try Tieba_FrsPage_FrsPageResponseData(jsonUTF8Bytes: cleaned)
    }

    private func removingCredentials(from value: Any) -> Any {
        if let fields = value as? [String: Any] {
            return fields.reduce(into: [String: Any]()) { result, field in
                guard !Self.credentialFields.contains(field.key.lowercased()) else { return }
                result[field.key] = removingCredentials(from: field.value)
            }
        }
        if let values = value as? [Any] { return values.map { removingCredentials(from: $0) } }
        return value
    }

    private func remember(_ snapshot: ForumPageSnapshot, for key: Key) {
        hot[key] = snapshot
        recency.removeAll { $0 == key }
        recency.append(key)
        while recency.count > 20 { hot[recency.removeFirst()] = nil }
    }
}
