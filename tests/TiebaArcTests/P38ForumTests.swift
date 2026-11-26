import XCTest
@testable import TiebaArc

final class P38ForumTests: XCTestCase {
    func testCompactStatisticsDoNotLoseEitherLabelAtLargeCounts() {
        XCTAssertEqual(ForumHeaderStatistics(memberCount: 0, postCount: 9_999).text,
                       "关注 0 · 帖子 9999")
        XCTAssertEqual(ForumHeaderStatistics(memberCount: 2_000_000_000, postCount: 1_000_000_000).text,
                       "关注 200000.0W · 帖子 100000.0W")
        XCTAssertEqual(ForumHeaderStatistics(memberCount: -1, postCount: -1).text,
                       "关注 0 · 帖子 0")
    }

    @MainActor
    func testFirstPageSnapshotDoesNotPromoteActivityArtOrShareThumbnailToHeader() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        var response = Tieba_FrsPage_FrsPageResponseData()
        response.page.currentPage = 1
        response.forum.id = 38
        response.forum.name = "compact"
        response.forum.avatar = "https://example.com/avatar-120.jpg"
        response.forum.fShareImg = "https://example.com/share-square.jpg"
        var activityImage = Tieba_FrsPage_HeadImgs()
        activityImage.imgURL = "https://example.com/activity-campaign.jpg"
        response.activityHead.headImgs = [activityImage]
        let key = ForumSnapshotStore.Key(uid: "", forumName: "compact", isGood: false, sort: 0)
        await store.save(response, for: key)
        let reopened = ForumSnapshotStore(cache: TabSnapshotCache(directory: directory))
        let snapshot = await reopened.restore(for: key)
        let restored = try XCTUnwrap(snapshot?.response)
        XCTAssertEqual(restored.forum.avatar, response.forum.avatar)
        XCTAssertFalse(restored.hasActivityHead)
        XCTAssertTrue(restored.activityHead.headImgs.isEmpty)
    }
}
