import XCTest
import SwiftUI
@testable import TiebaArc

final class P67ForumRefreshAndLayoutTests: XCTestCase {
    private func thread(_ id: Int64, created: Int32, replied: Int32 = 0, top: Int32 = 0) -> Tieba_ThreadInfo {
        var value = Tieba_ThreadInfo()
        value.id = id
        value.createTime = created
        value.lastTimeInt = replied
        value.isTop = top
        value.title = "帖子 \(id)"
        return value
    }

    func testCreatedTimeSortRepairsServerOrderAndKeepsPinnedRowsSeparate() {
        var snapshot = ForumFeedSnapshot()
        snapshot.commit([
            thread(1, created: 90),
            thread(2, created: 100, top: 1),
            thread(3, created: 80),
            thread(4, created: 100)
        ], refreshing: true, sort: 1)

        XCTAssertEqual(snapshot.pinned.map(\.tid), [2])
        XCTAssertEqual(snapshot.regular.map(\.tid), [4, 1, 3])
    }

    func testCreatedTimeSortPlacesMissingTimesLastAndPreservesTheirRelativeOrder() {
        var snapshot = ForumFeedSnapshot()
        snapshot.commit([
            thread(1, created: 0),
            thread(2, created: 90),
            thread(3, created: 0),
            thread(4, created: 100)
        ], refreshing: true, sort: 1)

        XCTAssertEqual(snapshot.regular.map(\.tid), [4, 2, 1, 3])
    }

    func testReplyTimeOrderLeavesServerOrderUntouched() {
        var snapshot = ForumFeedSnapshot()
        snapshot.commit([
            thread(1, created: 10, replied: 100),
            thread(2, created: 100, replied: 20)
        ], refreshing: true, sort: 0)

        XCTAssertEqual(snapshot.regular.map(\.tid), [1, 2])
    }

    func testForumPageRequestsUseRefreshThenPaginationLoadTypes() {
        let firstLatest = TiebaEndpoints.frsPageRequest(
            account: nil, forumName: "测试吧", page: 1, sortType: 0, isGood: false).data
        let nextLatest = TiebaEndpoints.frsPageRequest(
            account: nil, forumName: "测试吧", page: 2, sortType: 0, isGood: false).data
        let firstGood = TiebaEndpoints.frsPageRequest(
            account: nil, forumName: "测试吧", page: 1, sortType: 0, isGood: true).data
        let nextGood = TiebaEndpoints.frsPageRequest(
            account: nil, forumName: "测试吧", page: 2, sortType: 0, isGood: true).data

        XCTAssertEqual(firstLatest.loadType, 1)
        XCTAssertEqual(nextLatest.loadType, 2)
        XCTAssertEqual(firstGood.loadType, 1)
        XCTAssertEqual(nextGood.loadType, 2)
        XCTAssertEqual(firstLatest.sortType, 0)
        XCTAssertFalse(firstGood.hasSortType)
    }

    func testForumDisplayTimeFollowsActiveSort() {
        let value = thread(1, created: 1_000, replied: 2_000)
        XCTAssertFalse(value.relativeTime(for: .created).isEmpty)
        XCTAssertFalse(value.relativeTime(for: .lastReply).isEmpty)
        XCTAssertEqual(ThreadDisplayTime.created, .created)
    }

    @MainActor
    func testFeedForumNameHierarchyDefaultsOffAndPersists() {
        let suite = "com.tieba.arc.tests.p67.forum-name.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let initial = AppPreferences(defaults: defaults)
        XCTAssertFalse(initial.showFeedForumNameHierarchy)
        initial.showFeedForumNameHierarchy = true
        XCTAssertTrue(AppPreferences(defaults: defaults).showFeedForumNameHierarchy)
    }

    func testTabReselectionPopsAWindowedTabBackToRoot() {
        XCTAssertTrue(TabReselectionPolicy.shouldPopToRoot(
            isSelected: true, depth: 2, isTransitioning: false, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldPopToRoot(
            isSelected: false, depth: 2, isTransitioning: false, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldPopToRoot(
            isSelected: true, depth: 1, isTransitioning: false, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldPopToRoot(
            isSelected: true, depth: 2, isTransitioning: true, hasPresentedController: false))
    }

    func testReselectionCanReturnToTopWhileBackgroundRefreshIsRunning() {
        var state = TabReselectionState()
        state.observe(offset: 0)
        XCTAssertEqual(state.select(isLoading: false), .refresh)
        state.observe(offset: 240)
        XCTAssertEqual(state.select(isLoading: true), .scrollToTop)
        state.finishRefresh()
        state.observe(offset: 0)
        XCTAssertEqual(state.select(isLoading: false), .refresh)
    }

    func testFloatingRefreshHidesOnDownwardScrollAndReturnsOnUpwardScroll() {
        var visible = true
        visible = ForumFloatingRefreshVisibility.next(isVisible: visible, previousOffset: 20, offset: 40)
        XCTAssertFalse(visible)
        visible = ForumFloatingRefreshVisibility.next(isVisible: visible, previousOffset: 60, offset: 52)
        XCTAssertTrue(visible)
        XCTAssertTrue(ForumFloatingRefreshVisibility.next(
            isVisible: false, previousOffset: 80, offset: 0))
    }

    func testColumnPreferenceIsCappedByActualContainerWidth() {
        XCTAssertEqual(FeedGridMetrics.fittedColumnCount(preferred: 3, contentWidth: 760), 2)
        XCTAssertEqual(FeedGridMetrics.fittedColumnCount(preferred: 3, contentWidth: 340), 1)
        XCTAssertEqual(FeedGridMetrics.fittedColumnCount(preferred: 2, contentWidth: 1_200), 2)
        XCTAssertEqual(FeedGridMetrics.fittedColumnCount(preferred: 1, contentWidth: 1_200), 1)
    }

    func testCompactImageWidthsNeverExceedContinuationColumnWidth() {
        let available: CGFloat = 320
        XCTAssertLessThanOrEqual(ThreadImageLayout.compactSingleWidth(containerWidth: available), available)
        XCTAssertLessThanOrEqual(
            ThreadImageLayout.compactGridWidth(containerWidth: available, columnCount: 3),
            available)
    }
}
