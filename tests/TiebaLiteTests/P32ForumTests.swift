import XCTest
@testable import TiebaLite

final class P32ForumTests: XCTestCase {
    private func thread(_ id: Int64, top: Int32 = 0) -> Tieba_ThreadInfo {
        var result = Tieba_ThreadInfo()
        result.id = id
        result.isTop = top
        result.title = "帖子 \(id)"
        return result
    }

    func testPinnedThreadsAreNotRenderedInTheRegularFeed() {
        var snapshot = ForumFeedSnapshot()
        snapshot.commit([thread(1, top: 1), thread(2), thread(3, top: 2), thread(4)], refreshing: true)
        XCTAssertEqual(snapshot.pinned.map(\.tid), [1, 3])
        XCTAssertEqual(snapshot.regular.map(\.tid), [2, 4])
    }

    func testPaginationDeduplicatesAcrossPinnedAndRegularSections() {
        var snapshot = ForumFeedSnapshot()
        snapshot.commit([thread(1, top: 1), thread(2)], refreshing: true)
        snapshot.commit([thread(1, top: 1), thread(2), thread(3), thread(3)], refreshing: false)
        XCTAssertEqual(snapshot.pinned.map(\.tid), [1])
        XCTAssertEqual(snapshot.regular.map(\.tid), [2, 3])
    }

    func testRefreshReplacesTheSnapshotAndClearsRemovedPinnedThreads() {
        var snapshot = ForumFeedSnapshot()
        snapshot.commit([thread(1, top: 1), thread(2)], refreshing: true)
        snapshot.commit([thread(3)], refreshing: true)
        XCTAssertTrue(snapshot.pinned.isEmpty)
        XCTAssertEqual(snapshot.regular.map(\.tid), [3])
    }

    func testCollapsedPinnedRowsAreLimitedToTwoAndExpansionShowsAll() {
        var snapshot = ForumFeedSnapshot()
        snapshot.commit((1...5).map { thread(Int64($0), top: 1) }, refreshing: true)
        XCTAssertEqual(snapshot.visiblePinned(expanded: false).map(\.tid), [1, 2])
        XCTAssertEqual(snapshot.visiblePinned(expanded: true).map(\.tid), [1, 2, 3, 4, 5])
        XCTAssertEqual(snapshot.visiblePinned(expanded: false).count, 2)
    }

    func testSeparateCategorySnapshotsKeepTheirContent() {
        var latest = ForumFeedSnapshot()
        var good = ForumFeedSnapshot()
        latest.commit([thread(1, top: 1), thread(2)], refreshing: true)
        good.commit([thread(3)], refreshing: true)
        XCTAssertEqual(latest.regular.map(\.tid), [2])
        XCTAssertEqual(good.regular.map(\.tid), [3])
    }

    func testSparseForumResponseDoesNotEraseKnownAvatar() {
        var previous = Tieba_FrsPage_ForumInfo()
        previous.id = 7
        previous.name = "测试吧"
        previous.avatar = "https://example.com/forum.jpg"
        previous.slogan = "吧介绍"
        var sparse = Tieba_FrsPage_ForumInfo()
        sparse.id = 7
        let merged = ForumMetadata.merging(sparse, with: previous)
        XCTAssertEqual(merged.avatar, previous.avatar)
        XCTAssertEqual(merged.name, previous.name)
        XCTAssertEqual(merged.slogan, previous.slogan)
    }

    func testDifferentForumIdentityDoesNotReuseAnotherAvatar() {
        var previous = Tieba_FrsPage_ForumInfo()
        previous.id = 7
        previous.avatar = "https://example.com/first.jpg"
        var incoming = Tieba_FrsPage_ForumInfo()
        incoming.id = 8
        XCTAssertEqual(ForumMetadata.merging(incoming, with: previous).avatar, "")
    }
}
