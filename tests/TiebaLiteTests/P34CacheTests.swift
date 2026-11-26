import XCTest
import SwiftProtobuf
@testable import TiebaLite

final class P34CacheTests: XCTestCase {
    func testDiskSnapshotSeparatesAccountsGuestsAndTabs() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = TabSnapshotCache(directory: directory)
        let first = TabSnapshotCache.Key(uid: "one", scope: .recommendation)
        let second = TabSnapshotCache.Key(uid: "two", scope: .recommendation)
        let guest = TabSnapshotCache.Key(uid: "", scope: .recommendation)
        let inbox = TabSnapshotCache.Key(uid: "one", scope: .notificationReply)
        await cache.save(Data("first".utf8), for: first)
        await cache.save(Data("second".utf8), for: second)
        await cache.save(Data("guest".utf8), for: guest)
        await cache.save(Data("inbox".utf8), for: inbox)

        let reopened = TabSnapshotCache(directory: directory)
        let a = await reopened.snapshot(for: first)
        let b = await reopened.snapshot(for: second)
        let c = await reopened.snapshot(for: guest)
        let d = await reopened.snapshot(for: inbox)
        XCTAssertEqual(a?.payload, Data("first".utf8))
        XCTAssertEqual(b?.payload, Data("second".utf8))
        XCTAssertEqual(c?.payload, Data("guest".utf8))
        XCTAssertEqual(d?.payload, Data("inbox".utf8))
    }

    func testExpiredSnapshotDoesNotRestore() async {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = TabSnapshotCache(directory: directory, maximumAge: 60)
        let key = TabSnapshotCache.Key(uid: "one", scope: .forums)
        await cache.save(Data("old".utf8), for: key, savedAt: Date(timeIntervalSinceNow: -120))
        let snapshot = await cache.snapshot(for: key)
        XCTAssertNil(snapshot)
    }

    func testLateOldDiskWriteCannotReplaceNewerSnapshot() async {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = TabSnapshotCache(directory: directory)
        let key = TabSnapshotCache.Key(uid: "one", scope: .forums)
        let now = Date()
        await cache.save(Data("new".utf8), for: key, savedAt: now)
        await cache.save(Data("old".utf8), for: key, savedAt: now.addingTimeInterval(-1))
        let reopened = TabSnapshotCache(directory: directory)
        let snapshot = await reopened.snapshot(for: key)
        XCTAssertEqual(snapshot?.payload, Data("new".utf8))
    }

    func testCorruptSnapshotFallsBackToNetworkWithoutThrowing() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = TabSnapshotCache.Key(uid: "one", scope: .forums)
        let cache = TabSnapshotCache(directory: directory)
        await cache.save(Data("valid".utf8), for: key)
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil).first)
        try Data("broken".utf8).write(to: file)
        let reopened = TabSnapshotCache(directory: directory)
        let snapshot = await reopened.snapshot(for: key)
        XCTAssertNil(snapshot)
    }

    @MainActor
    func testTypedHotCacheAndDiskRoundTripKeepRecommendationAndForumData() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = TabSnapshotStore(cache: TabSnapshotCache(directory: directory))
        var response = Tieba_PersonalizedResponseData()
        // Unknown field 100 contains a fictional opaque server field that must not be persisted.
        var thread = try Tieba_ThreadInfo(serializedBytes: Data([0xA2, 0x06, 0x03, 0x78, 0x79, 0x7A]))
        thread.id = 123
        thread.title = "snapshot"
        thread.author.bduss = "fictional-author-credential"
        thread.author.nameShow = "display name"
        thread.lastReplyer.bduss = "fictional-replyer-credential"
        thread.originThreadInfo.author.bduss = "fictional-nested-credential"
        XCTAssertFalse(thread.unknownFields.data.isEmpty)
        response.threadList = [thread]
        await store.saveRecommendation(response, uid: "one")
        XCTAssertEqual(store.cachedRecommendation(uid: "one")?.threadList.first?.tid, 123)
        XCTAssertEqual(store.cachedRecommendation(uid: "one")?.threadList.first?.author.bduss, "")
        XCTAssertEqual(store.cachedRecommendation(uid: "one")?.threadList.first?.lastReplyer.bduss, "")
        XCTAssertEqual(store.cachedRecommendation(uid: "one")?.threadList.first?.originThreadInfo.author.bduss, "")
        XCTAssertEqual(store.cachedRecommendation(uid: "one")?.threadList.first?.author.nameShow, "display name")
        XCTAssertEqual(store.cachedRecommendation(uid: "one")?.threadList.first?.unknownFields.data, Data())
        XCTAssertEqual(response.threadList.first?.author.bduss, "fictional-author-credential")
        XCTAssertNil(store.cachedRecommendation(uid: "two"))
        var forum = Tieba_ForumRecommend_LikeForum()
        forum.forumID = 9
        forum.forumName = "forum"
        var history = Tieba_HistoryForumInfo()
        history.forumID = 10
        let date = Date()
        await store.saveForums(ForumTabSnapshot(likeForums: [forum], historyForums: [history], savedAt: date), uid: "one")
        let restored = TabSnapshotStore(cache: TabSnapshotCache(directory: directory))
        await restored.prewarm(uid: "one")
        XCTAssertEqual(restored.cachedRecommendation(uid: "one")?.threadList.first?.tid, 123)
        XCTAssertEqual(restored.cachedRecommendation(uid: "one")?.threadList.first?.author.bduss, "")
        XCTAssertEqual(restored.cachedForums(uid: "one")?.likeForums.first?.forumID, 9)
        XCTAssertEqual(restored.cachedForums(uid: "one")?.historyForums.first?.forumID, 10)
        XCTAssertEqual(restored.cachedForums(uid: "one")?.savedAt, date)
        XCTAssertNil(restored.cachedForums(uid: "two"))
    }

    func testRecommendationRefreshMatchesAndroidWireParameters() {
        let refresh = TiebaEndpoints.personalizedRequest(account: nil, loadType: 1, page: 1).data
        let next = TiebaEndpoints.personalizedRequest(account: nil, loadType: 2, page: 3).data
        XCTAssertEqual(refresh.loadType, 1)
        XCTAssertEqual(refresh.pn, 1)
        XCTAssertEqual(refresh.pageThreadCount, 11)
        XCTAssertEqual(refresh.qType, 1)
        XCTAssertEqual(refresh.newNetType, 1)
        XCTAssertEqual(refresh.requestTimes, 0)
        XCTAssertTrue(refresh.hasAppPos)
        XCTAssertEqual(refresh.appPos.addrTimestamp, 0)
        XCTAssertTrue(refresh.appPos.apConnected)
        XCTAssertEqual(refresh.appPos.apMac, "02:00:00:00:00:00")
        XCTAssertEqual(refresh.appPos.coordinateType, "BD09LL")
        XCTAssertEqual(next.loadType, 2)
        XCTAssertEqual(next.pn, 3)
    }

    func testNotificationSnapshotKeepsDisplayFieldsAndPagination() throws {
        let source = Data("""
        {"title":"title","content":"body","quote_content":"quote","thread_id":"12",
         "post_id":13,"time":"14","fname":"forum","unread":1,"is_floor":1,
         "replyer":{"id":"15","name":"author","name_show":"nickname","portrait":"p"},
         "quote_user":{"id":16,"name_show":"quoted"}}
        """.utf8)
        let message = try JSONDecoder().decode(MessageListResponse.MessageInfo.self, from: source)
        let encoded = try JSONEncoder().encode(NotificationPageSnapshot(items: [message, message], hasMore: true))
        let restored = try JSONDecoder().decode(NotificationPageSnapshot.self, from: encoded)
        let item = try XCTUnwrap(restored.items?.first)
        XCTAssertTrue(restored.hasMore)
        XCTAssertEqual(restored.items?.count, 1)
        XCTAssertEqual(item.thread_id?.value, 12)
        XCTAssertEqual(item.post_id?.value, 13)
        XCTAssertEqual(item.time?.value, 14)
        XCTAssertEqual(item.content, "body")
        XCTAssertEqual(item.quote_content, "quote")
        XCTAssertEqual(item.replyer?.id?.value, 15)
        XCTAssertEqual(item.replyer?.name_show, "nickname")
        XCTAssertEqual(item.quote_user?.name_show, "quoted")
        XCTAssertEqual(item.unread?.value, 1)
        XCTAssertEqual(item.is_floor?.value, 1)
    }

    func testProtobufSessionBypassesURLCache() {
        let client = TiebaAPIClient()
        XCTAssertEqual(client.session.configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertNil(client.session.configuration.urlCache)
    }

    @MainActor
    func testRecommendationRefreshCountsOnlyUniqueNewThreads() {
        let state = RecommendFeedState()
        var first = Tieba_ThreadInfo()
        first.id = 1
        var second = Tieba_ThreadInfo()
        second.id = 2
        var response = Tieba_PersonalizedResponseData()
        response.threadList = [first, second, second]
        state.threads = [first]
        state.apply(response, refresh: true, requestedPage: 1, reportsNewCount: true)
        XCTAssertEqual(state.threads.map(\.tid), [1, 2])
        XCTAssertEqual(state.refreshFeedback, "已更新，新增 1 条推荐")
        state.apply(response, refresh: true, requestedPage: 1, reportsNewCount: true)
        XCTAssertEqual(state.refreshFeedback, "推荐已是最新")
        XCTAssertEqual(state.pageCursor.page, 1)
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("P34CacheTests-\(UUID().uuidString)", isDirectory: true)
    }
}
