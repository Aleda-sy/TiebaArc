import XCTest
@testable import TiebaArc

final class P38TabReselectionTests: XCTestCase {
    func testScrolledFeedReturnsToTopBeforeItCanRefresh() {
        var state = TabReselectionState()
        state.observe(offset: 240)
        XCTAssertEqual(state.select(isLoading: false), .scrollToTop)
        XCTAssertEqual(state.select(isLoading: false), .scrollToTop)
        state.observe(offset: 70)
        XCTAssertEqual(state.select(isLoading: false), .scrollToTop, "Interrupted return can be resumed")
        state.observe(offset: 0)
        XCTAssertEqual(state.select(isLoading: false), .refresh)
    }

    func testTopRefreshIsExclusiveAndCanBeRepeatedAfterCompletion() {
        var state = TabReselectionState()
        XCTAssertEqual(state.select(isLoading: true), .ignore)
        XCTAssertEqual(state.select(isLoading: false), .refresh)
        XCTAssertEqual(state.select(isLoading: false), .ignore)
        state.finishRefresh()
        XCTAssertEqual(state.select(isLoading: false), .refresh)
    }

    func testTopThresholdIncludesBounceAndEightPoints() {
        var state = TabReselectionState()
        state.observe(offset: -60)
        XCTAssertEqual(state.select(isLoading: false), .refresh)
        state.finishRefresh()
        state.observe(offset: 8)
        XCTAssertEqual(state.select(isLoading: false), .refresh)
        state.finishRefresh()
        state.observe(offset: 8.1)
        XCTAssertEqual(state.select(isLoading: false), .scrollToTop)
    }

    func testOnlyTheAlreadySelectedUnobscuredRootReceivesReselection() {
        XCTAssertTrue(TabReselectionPolicy.shouldDispatch(isSelected: true, depth: 1,
                                                         isTransitioning: false, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldDispatch(isSelected: false, depth: 1,
                                                          isTransitioning: false, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldDispatch(isSelected: true, depth: 2,
                                                          isTransitioning: false, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldDispatch(isSelected: true, depth: 1,
                                                          isTransitioning: true, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldDispatch(isSelected: true, depth: 1,
                                                          isTransitioning: false, hasPresentedController: true))
    }

    func testWindowedStackUsesRootPopInsteadOfRefreshNotification() {
        XCTAssertTrue(TabReselectionPolicy.shouldPopToRoot(
            isSelected: true, depth: 2, isTransitioning: false, hasPresentedController: false))
        XCTAssertFalse(TabReselectionPolicy.shouldDispatch(
            isSelected: true, depth: 2, isTransitioning: false, hasPresentedController: false))
    }
}
