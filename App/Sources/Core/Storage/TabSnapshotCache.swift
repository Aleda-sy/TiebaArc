import Foundation
import CryptoKit
import SwiftProtobuf

/// Display-only response snapshots. Account cookies, tokens and request bodies never enter this cache.
actor TabSnapshotCache {
    enum Scope: String, Codable, CaseIterable, Hashable, Sendable {
        case recommendation, forums, notificationReply, notificationAt, notificationAgree
    }

    struct Key: Hashable, Codable, Sendable {
        let uid: String
        let scope: Scope
    }

    struct Snapshot: Codable, Sendable {
        let payload: Data
        let savedAt: Date
    }

    private struct Envelope: Codable {
        let version: Int
        let key: Key
        let snapshot: Snapshot
    }

    private let directory: URL
    private let maximumAge: TimeInterval
    private let maximumPayloadSize = 4 * 1024 * 1024
    private var memory: [Key: Snapshot] = [:]
    private var recency: [Key] = []

    init(directory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("TabSnapshots-v1", isDirectory: true),
         maximumAge: TimeInterval = 7 * 24 * 60 * 60) {
        self.directory = directory
        self.maximumAge = maximumAge
    }

    func snapshot(for key: Key) -> Snapshot? {
        if let value = memory[key], isUsable(value) {
            remember(value, for: key)
            return value
        }
        let url = fileURL(for: key)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= maximumPayloadSize * 2,
              let bytes = try? Data(contentsOf: url),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: bytes),
              envelope.version == 1, envelope.key == key, isUsable(envelope.snapshot) else {
            memory[key] = nil
            recency.removeAll { $0 == key }
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        remember(envelope.snapshot, for: key)
        return envelope.snapshot
    }

    func save(_ payload: Data, for key: Key, savedAt: Date = Date()) {
        guard payload.count <= maximumPayloadSize else { return }
        guard memory[key].map({ $0.savedAt <= savedAt }) ?? true else { return }
        let snapshot = Snapshot(payload: payload, savedAt: savedAt)
        remember(snapshot, for: key)
        let envelope = Envelope(version: 1, key: key, snapshot: snapshot)
        guard let bytes = try? JSONEncoder().encode(envelope) else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try bytes.write(to: fileURL(for: key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            // A disk-full or unavailable cache must never fail an otherwise successful refresh.
        }
    }

    private func isUsable(_ snapshot: Snapshot) -> Bool {
        let age = Date().timeIntervalSince(snapshot.savedAt)
        return age >= -60 && age <= maximumAge && snapshot.payload.count <= maximumPayloadSize
    }

    private func fileURL(for key: Key) -> URL {
        // The prefix distinguishes an anonymous session from any literal UID value.
        let identity = key.uid.isEmpty ? "guest" : "account:\(key.uid)"
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(digest)-\(key.scope.rawValue).json")
    }

    private func remember(_ snapshot: Snapshot, for key: Key) {
        memory[key] = snapshot
        recency.removeAll { $0 == key }
        recency.append(key)
        while recency.count > 20 { memory[recency.removeFirst()] = nil }
    }
}

struct ForumTabSnapshot: Sendable {
    var likeForums: [Tieba_ForumRecommend_LikeForum]
    var historyForums: [Tieba_HistoryForumInfo]
    var savedAt = Date()
}

/// Main-actor hot reads are synchronous; the actor performs disk work away from the UI executor.
@MainActor
final class TabSnapshotStore {
    static let shared = TabSnapshotStore()
    private let cache: TabSnapshotCache
    private var hot: [TabSnapshotCache.Key: TabSnapshotCache.Snapshot] = [:]
    private var recency: [TabSnapshotCache.Key] = []
    private var recommendationHot: [String: Tieba_PersonalizedResponseData] = [:]
    private var forumsHot: [String: ForumTabSnapshot] = [:]
    private var forumRefreshes: [String: Task<ForumTabSnapshot, Error>] = [:]
    private var forumRevisions: [String: UInt64] = [:]
    private static let credentialFields: Set<String> = [
        "bduss", "stoken", "tbs", "cookie", "token", "accesstoken", "refreshtoken", "usertoken", "password",
    ]

    private struct ForumPayload: Codable {
        let liked: [Data]
        let history: [Data]
    }

    init(cache: TabSnapshotCache = TabSnapshotCache()) { self.cache = cache }

    func cachedData(uid: String, scope: TabSnapshotCache.Scope) -> TabSnapshotCache.Snapshot? {
        let key = TabSnapshotCache.Key(uid: uid, scope: scope)
        guard let snapshot = hot[key] else { return nil }
        guard Date().timeIntervalSince(snapshot.savedAt) <= 7 * 24 * 60 * 60 else {
            hot[key] = nil
            recency.removeAll { $0 == key }
            return nil
        }
        remember(snapshot, for: key)
        return snapshot
    }

    func restoreData(uid: String, scope: TabSnapshotCache.Scope) async -> TabSnapshotCache.Snapshot? {
        if let snapshot = cachedData(uid: uid, scope: scope) { return snapshot }
        let key = TabSnapshotCache.Key(uid: uid, scope: scope)
        guard let snapshot = await cache.snapshot(for: key) else { return nil }
        // A concurrent refresh may have populated a newer hot entry while disk was being read.
        if let current = cachedData(uid: uid, scope: scope) { return current }
        remember(snapshot, for: key)
        return snapshot
    }

    func saveData(_ payload: Data, uid: String, scope: TabSnapshotCache.Scope, savedAt: Date = Date()) async {
        guard payload.count <= 4 * 1024 * 1024 else { return }
        let key = TabSnapshotCache.Key(uid: uid, scope: scope)
        guard hot[key].map({ $0.savedAt <= savedAt }) ?? true else { return }
        remember(.init(payload: payload, savedAt: savedAt), for: key)
        await cache.save(payload, for: key, savedAt: savedAt)
    }

    func cachedRecommendation(uid: String) -> Tieba_PersonalizedResponseData? {
        recommendationHot[uid]
    }

    func restoreRecommendation(uid: String) async -> Tieba_PersonalizedResponseData? {
        if let current = recommendationHot[uid] { return current }
        guard let snapshot = await restoreData(uid: uid, scope: .recommendation) else { return nil }
        if let current = recommendationHot[uid] { return current }
        guard let response = try? Tieba_PersonalizedResponseData(serializedBytes: snapshot.payload) else { return nil }
        recommendationHot[uid] = response
        return response
    }

    func saveRecommendation(_ response: Tieba_PersonalizedResponseData, uid: String) async {
        guard let display = try? displayMessage(response), let data = try? display.serializedData() else { return }
        recommendationHot[uid] = display
        await saveData(data, uid: uid, scope: .recommendation)
    }

    func cachedForums(uid: String) -> ForumTabSnapshot? {
        forumsHot[uid]
    }

    func restoreForums(uid: String) async -> ForumTabSnapshot? {
        if let current = forumsHot[uid] { return current }
        let data = await restoreData(uid: uid, scope: .forums)
        if let current = forumsHot[uid] { return current }
        guard let snapshot = decodeForums(data) else { return nil }
        forumsHot[uid] = snapshot
        return snapshot
    }

    func saveForums(_ snapshot: ForumTabSnapshot, uid: String) async {
        forumRevisions[uid] = (forumRevisions[uid] ?? 0) &+ 1
        await persistForums(snapshot, uid: uid)
    }

    private func persistForums(_ snapshot: ForumTabSnapshot, uid: String, expectedRevision: UInt64? = nil) async {
        if let expectedRevision, (forumRevisions[uid] ?? 0) != expectedRevision { return }
        let key = TabSnapshotCache.Key(uid: uid, scope: .forums)
        guard hot[key].map({ $0.savedAt <= snapshot.savedAt }) ?? true else { return }
        guard let safeLiked = try? snapshot.likeForums.map({ try displayMessage($0) }),
              let safeHistory = try? snapshot.historyForums.map({ try displayMessage($0) }),
              let liked = try? safeLiked.map({ try $0.serializedData() }),
              let history = try? safeHistory.map({ try $0.serializedData() }),
              let data = try? JSONEncoder().encode(ForumPayload(liked: liked, history: history)) else { return }
        // Revision check, serialization and typed hot-cache commit share one actor turn.
        forumsHot[uid] = ForumTabSnapshot(likeForums: safeLiked, historyForums: safeHistory, savedAt: snapshot.savedAt)
        await saveData(data, uid: uid, scope: .forums, savedAt: snapshot.savedAt)
    }

    /// Shared by startup prefetch and the forums tab, so simultaneous entry sends one request pair.
    func refreshForums(uid: String) async throws -> ForumTabSnapshot {
        guard (ActiveAccount.snapshot()?.uid ?? "") == uid else { throw CancellationError() }
        if let task = forumRefreshes[uid] { return try await task.value }
        let revision = forumRevisions[uid] ?? 0
        let task = Task { @MainActor in
            async let followed = TiebaExtraEndpoints.forumRecommend(client: .shared)
            async let history = try? TiebaExtraEndpoints.historyForum(client: .shared)
            let (response, recent) = try await (followed, history)
            guard (ActiveAccount.snapshot()?.uid ?? "") == uid else { throw CancellationError() }
            // A successful unfollow may have saved a newer local snapshot during this request.
            guard (self.forumRevisions[uid] ?? 0) == revision else {
                guard let current = self.cachedForums(uid: uid) else { throw CancellationError() }
                return current
            }
            let snapshot = ForumTabSnapshot(
                likeForums: response.likeForum,
                historyForums: recent?.historyForum ?? self.cachedForums(uid: uid)?.historyForums ?? [])
            await self.persistForums(snapshot, uid: uid, expectedRevision: revision)
            return self.cachedForums(uid: uid) ?? snapshot
        }
        forumRefreshes[uid] = task
        defer { forumRefreshes[uid] = nil }
        return try await task.value
    }

    /// Disk-only startup prewarm. Each tab still revalidates its response over the network.
    func prewarm(uid: String) async {
        for scope in TabSnapshotCache.Scope.allCases {
            guard !Task.isCancelled else { return }
            switch scope {
            case .recommendation: _ = await restoreRecommendation(uid: uid)
            case .forums: _ = await restoreForums(uid: uid)
            case .notificationReply, .notificationAt, .notificationAgree:
                _ = await restoreData(uid: uid, scope: scope)
            }
        }
    }

    private func decodeForums(_ snapshot: TabSnapshotCache.Snapshot?) -> ForumTabSnapshot? {
        guard let snapshot,
              let payload = try? JSONDecoder().decode(ForumPayload.self, from: snapshot.payload),
              let liked = try? payload.liked.map({ try Tieba_ForumRecommend_LikeForum(serializedBytes: $0) }),
              let history = try? payload.history.map({ try Tieba_HistoryForumInfo(serializedBytes: $0) }) else { return nil }
        return ForumTabSnapshot(likeForums: liked, historyForums: history, savedAt: snapshot.savedAt)
    }

    private func displayMessage<M: SwiftProtobuf.Message>(_ message: M) throws -> M {
        // Protobuf JSON omits unknown wire fields, and some known display models contain BDUSS.
        let json: Data = try message.jsonUTF8Bytes()
        let object = try JSONSerialization.jsonObject(with: json)
        let cleaned = try JSONSerialization.data(withJSONObject: removingCredentials(from: object))
        return try M(jsonUTF8Bytes: cleaned)
    }

    private func removingCredentials(from value: Any) -> Any {
        if let object = value as? [String: Any] {
            return object.reduce(into: [String: Any]()) { result, field in
                guard !Self.credentialFields.contains(field.key.lowercased()) else { return }
                result[field.key] = removingCredentials(from: field.value)
            }
        }
        if let array = value as? [Any] { return array.map { removingCredentials(from: $0) } }
        return value
    }

    private func remember(_ snapshot: TabSnapshotCache.Snapshot, for key: TabSnapshotCache.Key) {
        hot[key] = snapshot
        recency.removeAll { $0 == key }
        recency.append(key)
        while recency.count > 20 {
            let evicted = recency.removeFirst()
            hot[evicted] = nil
            switch evicted.scope {
            case .recommendation: recommendationHot[evicted.uid] = nil
            case .forums: forumsHot[evicted.uid] = nil
            case .notificationReply, .notificationAt, .notificationAgree: break
            }
        }
    }
}
