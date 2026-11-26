import XCTest
import SwiftProtobuf
@testable import TiebaArc

final class P36ForumTests: XCTestCase {
    func testDirectoryPreviewKeepsAvatarLevelAndIntro() {
        var forum = Tieba_ForumRecommend_LikeForum()
        forum.forumID = 36
        forum.forumName = "  测试吧 \n"
        forum.avatar = "https://example.com/forum.png"
        forum.levelID = 9
        forum.content = "吧简介"
        let preview = ForumPreview(forum: forum)
        XCTAssertEqual(preview.id, 36)
        XCTAssertEqual(preview.name, "测试吧")
        XCTAssertEqual(preview.avatar, "https://example.com/forum.png")
        XCTAssertEqual(preview.level, 9)
        XCTAssertEqual(preview.intro, "吧简介")
        forum.avatar = "https://example.com/changed.png"
        XCTAssertEqual(preview.avatar, "https://example.com/forum.png")

        var history = Tieba_HistoryForumInfo()
        history.forumID = 37
        history.forumName = "最近访问"
        history.avatar = "https://example.com/history.png"
        history.levelID = 5
        XCTAssertEqual(ForumPreview(history: history).level, 5)
        XCTAssertEqual(ForumPreview(history: history).avatar, "https://example.com/history.png")
    }

    @MainActor
    func testFeedForumRouteCarriesNativeAvatarBeforeWarmCacheFallback() {
        var thread = Tieba_ThreadInfo()
        thread.forumID = 38
        thread.forumName = "预览测试"
        thread.forumInfo.avatar = "https://example.com/native.png"
        ForumAvatarCache.shared.remember(name: thread.forumName, avatar: "https://example.com/cached.png")
        guard let route = FeedNavigationContext().forumRoute(for: thread),
              case let .forum(name, preview) = route else {
            return XCTFail("A forum badge must produce a forum route")
        }
        XCTAssertEqual(name, "预览测试")
        XCTAssertEqual(preview?.avatar, "https://example.com/native.png")
        XCTAssertNil(FeedNavigationContext(currentForumName: thread.forumName).forumRoute(for: thread))
        thread.forumInfo.avatar = ""
        XCTAssertEqual(ForumPreview(thread: thread, cachedAvatar: "https://example.com/cached.png").avatar,
                       "https://example.com/cached.png")
        thread.forumName = ""
        thread.forumID = 0
        thread.forumInfo.name = "嵌套吧名"
        thread.forumInfo.id = 39
        let nested = ForumPreview(thread: thread)
        XCTAssertEqual(nested.name, "嵌套吧名")
        XCTAssertEqual(nested.id, 39)
    }

    func testHeaderUsesNativeNonAdImageAndFallsBackToBlurredAvatar() {
        var response = Tieba_FrsPage_FrsPageResponseData()
        var image = Tieba_FrsPage_HeadImgs()
        image.imgURL = "javascript:invalid"
        image.coverURL = "https://example.com/header.jpg"
        response.activityHead.headImgs = [image]
        XCTAssertEqual(ForumHeaderArtwork.serverImage(in: response), "https://example.com/header.jpg")
        let artwork = ForumHeaderArtwork(headerImage: ForumHeaderArtwork.serverImage(in: response) ?? "",
                                         avatar: "https://example.com/avatar.png")
        XCTAssertFalse(artwork.usesAvatar)
        response.activityHead.isAd = true
        XCTAssertNil(ForumHeaderArtwork.serverImage(in: response))
        let fallback = ForumHeaderArtwork(headerImage: "", avatar: "https://example.com/avatar.png")
        XCTAssertTrue(fallback.usesAvatar)
        XCTAssertEqual(fallback.url?.absoluteString, "https://example.com/avatar.png")
    }

    @MainActor
    func testFirstPageCacheSeparatesAccountForumSegmentAndSort() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let key = ForumSnapshotStore.Key(uid: "one", forumName: "测试", isGood: false, sort: 0)
        await store.save(response(title: "first"), for: key)
        XCTAssertEqual(store.cached(for: key)?.response.threadList.first?.title, "first")
        let otherKeys: [ForumSnapshotStore.Key] = [
            .init(uid: "two", forumName: "测试", isGood: false, sort: 0),
            .init(uid: "one", forumName: "另一个吧", isGood: false, sort: 0),
            .init(uid: "one", forumName: "测试", isGood: true, sort: 0),
            .init(uid: "one", forumName: "测试", isGood: false, sort: 1),
        ]
        let reopened = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        for other in otherKeys {
            let value = await reopened.restore(for: other)
            XCTAssertNil(value)
        }
        let restored = await reopened.restore(for: key)
        XCTAssertEqual(restored?.response.threadList.first?.title, "first")
        XCTAssertEqual(restored?.response.page.hasMore_p, 1)
    }

    @MainActor
    func testCacheGuestIdentityCannotCollideWithLiteralAccountOrDelimitedNames() async {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let guest = ForumSnapshotStore.Key(uid: "", forumName: "a:good:1", isGood: false, sort: 0)
        let account = ForumSnapshotStore.Key(uid: "guest", forumName: "a:good:1", isGood: false, sort: 0)
        await store.save(response(title: "guest"), for: guest)
        await store.save(response(title: "account"), for: account)
        let reopened = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let guestValue = await reopened.restore(for: guest)
        let accountValue = await reopened.restore(for: account)
        XCTAssertEqual(guestValue?.response.threadList.first?.title, "guest")
        XCTAssertEqual(accountValue?.response.threadList.first?.title, "account")
    }

    @MainActor
    func testSnapshotStripsCredentialsUnknownFieldsAndPrewarmsForumAvatars() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        var data = response(title: "display")
        var thread = try Tieba_ThreadInfo(serializedBytes: Data([0xA2, 0x06, 0x03, 0x78, 0x79, 0x7A]))
        thread.id = 36
        thread.forumName = "P36头像预热"
        thread.forumInfo.avatar = "https://example.com/prewarm.png"
        thread.author.bduss = "fictional-credential"
        thread.author.nameShow = "显示名"
        data.threadList = [thread]
        var user = Tieba_User()
        user.bduss = "fictional-user-credential"
        data.userList = [user]
        let key = ForumSnapshotStore.Key(uid: "one", forumName: "P36头像预热", isGood: false, sort: 0)
        await store.save(data, for: key)
        let safe = try XCTUnwrap(store.cached(for: key)?.response)
        XCTAssertEqual(safe.threadList.first?.author.bduss, "")
        XCTAssertEqual(safe.threadList.first?.author.nameShow, "显示名")
        XCTAssertEqual(safe.threadList.first?.unknownFields.data, Data())
        XCTAssertEqual(safe.userList.first?.bduss, "")
        XCTAssertEqual(data.threadList.first?.author.bduss, "fictional-credential")
        XCTAssertEqual(ForumAvatarCache.shared.url(for: "P36头像预热")?.absoluteString,
                       "https://example.com/prewarm.png")
        let reopened = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let disk = await reopened.restore(for: key)
        XCTAssertEqual(disk?.response.threadList.first?.author.bduss, "")
        XCTAssertEqual(disk?.response.threadList.first?.unknownFields.data, Data())
    }

    @MainActor
    func testPaginationAndLateOldResponseCannotReplaceCachedFirstPage() async {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let key = ForumSnapshotStore.Key(uid: "one", forumName: "测试", isGood: false, sort: 0)
        let now = Date()
        await store.save(response(title: "new"), for: key, savedAt: now)
        await store.save(response(title: "old"), for: key, savedAt: now.addingTimeInterval(-30))
        var next = response(title: "page two")
        next.page.currentPage = 2
        await store.save(next, for: key, savedAt: now.addingTimeInterval(1))
        XCTAssertEqual(store.cached(for: key)?.response.threadList.first?.title, "new")
        let reopened = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let disk = await reopened.restore(for: key)
        XCTAssertEqual(disk?.response.threadList.first?.title, "new")
    }

    func testRegularFeedStaysWithinTwoOrThreeReadableColumns() {
        XCTAssertEqual(FeedGridMetrics.columnCount(for: 744), 2)
        XCTAssertEqual(FeedGridMetrics.columnCount(for: 1_024), 2)
        XCTAssertEqual(FeedGridMetrics.columnCount(for: 1_194), 3)
        XCTAssertEqual(FeedGridMetrics.columnCount(for: 4_000), 3)
        XCTAssertEqual(FeedGridMetrics.columnCount(for: .infinity), 3)
    }

    @MainActor
    func testChangingSortInvalidatesInFlightWorkAndDiscardsTheOtherQuery() {
        let state = ForumFeedState()
        state.prepare(accountUID: "one", sort: 0)
        state.snapshot.commit(response(title: "reply order").threadList, refreshing: true)
        state.cursor.commit(query: 0, page: 1, hasMore: true)
        state.hasRevalidated = true
        let request = state.requests.begin()
        state.prepare(accountUID: "one", sort: 1)
        XCTAssertTrue(state.snapshot.isEmpty)
        XCTAssertNil(state.cursor.query)
        XCTAssertFalse(state.hasRevalidated)
        XCTAssertFalse(state.requests.isCurrent(request))
    }

    @MainActor
    func testOldSnapshotExpiresFromBothDiskAndHotReads() async {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let key = ForumSnapshotStore.Key(uid: "one", forumName: "测试", isGood: false, sort: 0)
        await store.save(response(title: "expired"), for: key, savedAt: Date(timeIntervalSinceNow: -8 * 24 * 60 * 60))
        XCTAssertNil(store.cached(for: key))
        let restored = await store.restore(for: key)
        XCTAssertNil(restored)
    }

    private func response(title: String) -> Tieba_FrsPage_FrsPageResponseData {
        var response = Tieba_FrsPage_FrsPageResponseData()
        response.forum.id = 36
        response.forum.name = "测试"
        response.page.currentPage = 1
        response.page.hasMore_p = 1
        var thread = Tieba_ThreadInfo()
        thread.id = 36
        thread.title = title
        response.threadList = [thread]
        return response
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("P36Forum-\(UUID().uuidString)", isDirectory: true)
    }
}
