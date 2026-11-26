import XCTest
@testable import TiebaLite

final class P33NavigationTests: XCTestCase {
    func testThreadToolbarBuildsTheSameValueForumRouteAsRootEntries() {
        XCTAssertEqual(ThreadNavigationContext(forumName: " 小米 ").forumRoute, .forum("小米"))
        XCTAssertNil(ThreadNavigationContext(forumName: " \n ").forumRoute)
    }

    func testForumThreadForumThreadSequenceRetainsEachValue() throws {
        var first = Tieba_ThreadInfo()
        first.id = 101
        first.forumID = 7
        first.forumName = "小米"
        first.title = "第一帖"
        var second = first
        second.id = 102
        second.title = "第二帖"
        let context = FeedNavigationContext(currentForumName: "小米")
        let forumFromThread = try XCTUnwrap(ThreadNavigationContext(forumName: first.forumName).forumRoute)
        let stack: [AppRoute] = [.forum("小米"), context.threadRoute(for: first),
                                 forumFromThread, context.threadRoute(for: second)]
        guard case .thread(let id, let title, let forumId, _, _, _) = try XCTUnwrap(stack.last) else {
            return XCTFail("A thread selection must append a thread value, not another forum")
        }
        XCTAssertEqual(id, 102)
        XCTAssertEqual(title, "第二帖")
        XCTAssertEqual(forumId, 7)
        XCTAssertEqual(Array(stack.dropLast()).count, 3)
        XCTAssertNil(context.forumRoute(for: second))
    }

    func testListRouteCarriesAnImmutablePreviewAndCurrentForumFallback() {
        var thread = Tieba_ThreadInfo()
        thread.id = 9
        thread.author.id = 22
        thread.author.nameShow = "预览昵称"
        thread.author.portrait = "author22"
        let route = FeedNavigationContext(currentForumName: "测试吧")
            .threadRoute(for: thread, forumAvatar: "https://example.com/forum.jpg")
        guard case .thread(_, _, _, _, _, let preview) = route else { return XCTFail() }
        XCTAssertEqual(preview?.authorName, "预览昵称")
        XCTAssertTrue(preview?.authorAvatar.contains("author22") == true)
        XCTAssertEqual(preview?.forumName, "测试吧")
        XCTAssertEqual(preview?.forumAvatar, "https://example.com/forum.jpg")
    }

    @MainActor
    func testPhotoTransitionTracksVisibleImageAndFallsBackToTrigger() {
        let state = PhotoTransitionState()
        let trigger = PhotoSourceID(postID: 100, index: 0)
        let next = PhotoSourceID(postID: 100, index: 1)
        state.register(trigger, photoID: "one")
        state.register(next, photoID: "two")
        state.begin(at: trigger)
        state.select(photoID: "two")
        XCTAssertEqual(state.sourceID, next)
        state.select(photoID: "only-in-picpage")
        XCTAssertEqual(state.sourceID, trigger)
        state.select(photoID: "one")
        XCTAssertEqual(state.sourceID, trigger)
    }

    @MainActor
    func testPhotoSourceIdentitySeparatesRepeatedPicturesAcrossFloors() {
        let first = PhotoSourceID(postID: 1, index: 0)
        let second = PhotoSourceID(postID: 2, index: 0)
        XCTAssertNotEqual(first, second)
        let state = PhotoTransitionState()
        state.register(first, photoID: "same")
        state.register(second, photoID: "same")
        state.begin(at: second)
        state.select(photoID: "same")
        XCTAssertEqual(state.sourceID, second)
    }

    @MainActor
    func testPhotoSourceRetainsPresentationSourcesUntilDismissalCompletes() {
        let state = PhotoTransitionState()
        let source = PhotoSourceID(postID: 7, index: 0)
        let next = PhotoSourceID(postID: 7, index: 1)
        state.register(source, photoID: "one")
        state.register(next, photoID: "two")
        state.begin(at: source)
        state.remove(next)
        state.select(photoID: "two")
        XCTAssertEqual(state.sourceID, next)
        state.end()
        state.remove(next)
        state.begin(at: source)
        state.select(photoID: "two")
        XCTAssertEqual(state.sourceID, source)
    }

    @MainActor
    func testForumAvatarCacheDoesNotReplaceKnownAvatarWithSparseOrInvalidData() {
        let cache = ForumAvatarCache()
        cache.remember(name: " 测试 ", avatar: "https://example.com/avatar.png")
        cache.remember(name: "测试", avatar: "")
        cache.remember(name: "测试", avatar: "file:///tmp/not-a-network-image")
        XCTAssertEqual(cache.url(for: "测试")?.absoluteString, "https://example.com/avatar.png")
        XCTAssertNil(cache.url(for: "另一个吧"))
    }
}
