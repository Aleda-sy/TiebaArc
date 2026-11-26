import XCTest
@testable import TiebaLite

final class P35FeedTests: XCTestCase {
    func testWaterfallUsesTwoThreeOrFourColumns() {
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: 744), 2)
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: 1_024), 2)
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: 1_032), 2)
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: 1_194), 3)
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: 1_376), 3)
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: 1_600), 4)
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: 4_000), 4)
        XCTAssertEqual(FeedWaterfallMetrics.columnCount(for: .infinity), 4)
        XCTAssertEqual(FeedWaterfallMetrics.horizontalMargin, 16)
        XCTAssertTrue((12...14).contains(FeedWaterfallMetrics.gap))
    }

    func testWaterfallBalancesMeasuredHeightsAndPreservesOrder() {
        let plan = FeedWaterfallMetrics.placements(heights: [300, 100, 100, 100, 100], columns: 2)
        XCTAssertEqual(plan.map(\.column), [0, 1, 1, 1, 0])
        XCTAssertEqual(plan[2].y, 100 + FeedWaterfallMetrics.gap)
        XCTAssertEqual(plan[4].y, 300 + FeedWaterfallMetrics.gap)
        XCTAssertEqual(FeedWaterfallMetrics.placements(heights: [], columns: 3), [])
    }

    func testImageRatiosAreClampedWithoutDividingByZero() {
        XCTAssertEqual(FeedWaterfallMetrics.imageRatio(width: 100, height: 1_000), 0.72)
        XCTAssertEqual(FeedWaterfallMetrics.imageRatio(width: 2_000, height: 100), 1.45)
        XCTAssertEqual(FeedWaterfallMetrics.imageRatio(width: 600, height: 500), 1.2)
        XCTAssertEqual(FeedWaterfallMetrics.imageRatio(width: 0, height: 0), 1)
    }

    func testCompactMediaOpensViewerAndWaterfallMediaOpensThread() {
        XCTAssertEqual(FeedCardPresentation.compact.imageDestination, .photoViewer)
        XCTAssertEqual(FeedCardPresentation.waterfall.imageDestination, .thread)
        XCTAssertEqual(FeedCardPresentation.compact.textDestination, .thread)
        XCTAssertEqual(FeedCardPresentation.waterfall.textDestination, .thread)
    }

    func testThreadShareTextContainsTitleAndCanonicalURL() {
        XCTAssertEqual(TiebaShareText.thread(title: "  帖子标题\n", tid: 123),
                       "帖子标题\nhttps://tieba.baidu.com/p/123")
        XCTAssertEqual(TiebaShareText.thread(title: "  \n", tid: 123), "https://tieba.baidu.com/p/123")
    }

    func testFeedLikeReadsTopLevelCountAndNestedProtocolFlag() {
        var thread = makeThread(liked: true, count: 8)
        thread.agreeNum = 9
        let state = FeedAgreementState(thread: thread)
        XCTAssertTrue(state.isLiked)
        XCTAssertEqual(state.count, 9)
        thread.clearAgree()
        XCTAssertFalse(FeedAgreementState(thread: thread).isLiked)
        XCTAssertEqual(FeedAgreementState(thread: thread).count, 9)
    }

    @MainActor
    func testLikeUsesNativeFlagAndFirstPostIDThenOptimisticallyUpdates() async {
        let store = FeedAgreementStore()
        let thread = makeThread(liked: false, count: 9)
        var requests: [Int] = []
        let error = await store.toggle(thread: thread, accountID: "fixture", safeMode: false) { tid, pid, op in
            XCTAssertEqual(tid, 123)
            XCTAssertEqual(pid, 456)
            XCTAssertEqual(store.state(for: thread, accountID: "fixture").count, 10)
            XCTAssertTrue(store.state(for: thread, accountID: "fixture").isLiked)
            XCTAssertTrue(store.state(for: thread, accountID: "fixture").isSubmitting)
            requests.append(op)
        }
        XCTAssertNil(error)
        XCTAssertEqual(requests, [0])
        XCTAssertFalse(store.state(for: thread, accountID: "fixture").isSubmitting)
        _ = await store.toggle(thread: thread, accountID: "fixture", safeMode: false) { _, _, op in
            requests.append(op)
        }
        XCTAssertEqual(requests, [0, 1])
        XCTAssertEqual(store.state(for: thread, accountID: "fixture").count, 9)
    }

    @MainActor
    func testLikeFailureRollsBackAndDuplicateTapDoesNotSubmit() async {
        let store = FeedAgreementStore()
        let thread = makeThread(liked: true, count: 1)
        enum Failure: Error { case fixture }
        let error = await store.toggle(thread: thread, accountID: "fixture", safeMode: false) { _, _, op in
            XCTAssertEqual(op, 1)
            XCTAssertEqual(store.state(for: thread, accountID: "fixture").count, 0)
            _ = await store.toggle(thread: thread, accountID: "fixture", safeMode: false) { _, _, _ in
                XCTFail("A pending request must reject a second tap")
            }
            throw Failure.fixture
        }
        XCTAssertNotNil(error)
        XCTAssertTrue(store.state(for: thread, accountID: "fixture").isLiked)
        XCTAssertEqual(store.state(for: thread, accountID: "fixture").count, 1)
        XCTAssertFalse(store.state(for: thread, accountID: "fixture").isSubmitting)
    }

    @MainActor
    func testLikeGuardsDoNotMutateOrSendAndAccountStateIsIsolated() async {
        let store = FeedAgreementStore()
        let thread = makeThread(liked: false, count: 0)
        let operation: FeedAgreementStore.Operation = { _, _, _ in XCTFail("Guarded write") }
        let guestError = await store.toggle(thread: thread, accountID: nil, safeMode: false, operation: operation)
        let safeError = await store.toggle(thread: thread, accountID: "fixture", safeMode: true, operation: operation)
        var missingPost = thread
        missingPost.firstPostID = 0
        let missingError = await store.toggle(thread: missingPost, accountID: "fixture", safeMode: false,
                                              operation: operation)
        XCTAssertNotNil(guestError)
        XCTAssertNotNil(safeError)
        XCTAssertNotNil(missingError)
        XCTAssertEqual(store.state(for: thread, accountID: "fixture").count, 0)
        _ = await store.toggle(thread: thread, accountID: "fixture", safeMode: false) { _, _, _ in }
        store.synchronize(thread: thread, accountID: "fixture")
        XCTAssertEqual(store.state(for: thread, accountID: "fixture").count, 1)
        XCTAssertEqual(store.state(for: thread, accountID: "another").count, 0)
    }

    private func makeThread(liked: Bool, count: Int64) -> Tieba_ThreadInfo {
        var thread = Tieba_ThreadInfo()
        thread.id = 123
        thread.threadID = 123
        thread.firstPostID = 456
        thread.agree.hasAgree_p = liked ? 1 : 0
        thread.agree.agreeNum = count
        return thread
    }
}
