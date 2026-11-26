import XCTest
@testable import TiebaArc

final class P39GridTests: XCTestCase {
    func testCardsFollowTheShortestColumnWithoutWaitingForTheirRow() {
        let plan = FeedWaterfallPlan(width: 612, columns: 2, spacing: 12,
                                     heights: [300, 120, 80, 100])
        XCTAssertEqual(plan.columnWidth, 300)
        XCTAssertEqual(plan.frames.map(\.origin), [
            CGPoint(x: 0, y: 0), CGPoint(x: 312, y: 0),
            CGPoint(x: 312, y: 132), CGPoint(x: 312, y: 224),
        ])
        XCTAssertEqual(plan.height, 324)
    }

    func testAppendingAPageDoesNotMoveExistingCardsBetweenColumns() {
        let first = FeedWaterfallPlan(width: 924, columns: 3, spacing: 12,
                                      heights: [240, 100, 180, 90])
        let next = FeedWaterfallPlan(width: 924, columns: 3, spacing: 12,
                                     heights: [240, 100, 180, 90, 150, 130])
        XCTAssertEqual(Array(next.frames.prefix(first.frames.count)), first.frames)
        XCTAssertEqual(next.frames[4].minY, 192)
        XCTAssertEqual(next.frames[5].minY, 214)
    }

    func testEachColumnHasExactlyTwelvePointsBetweenConsecutiveCards() {
        let plan = FeedWaterfallPlan(width: 900, columns: 3, spacing: FeedGridMetrics.gap,
                                     heights: [340, 80, 210, 100, 180, 300, 120, 240])
        XCTAssertEqual(FeedGridMetrics.gap, 12)
        for x in Set(plan.frames.map(\.minX)) {
            let column = plan.frames.filter { $0.minX == x }
            for pair in zip(column, column.dropFirst()) {
                XCTAssertEqual(pair.1.minY - pair.0.maxY, 12)
            }
        }
        XCTAssertEqual(plan.height, plan.frames.map(\.maxY).max() ?? 0)
    }

    func testEmptyAndInvalidMeasurementsStayFinite() {
        XCTAssertEqual(FeedWaterfallPlan(width: 744, columns: 2, spacing: 12,
                                         heights: []).height, 0)
        let plan = FeedWaterfallPlan(width: .infinity, columns: 0, spacing: -10,
                                     heights: [.nan, -.infinity, -40, 100])
        XCTAssertGreaterThan(plan.columnWidth, 0)
        XCTAssertTrue(plan.height.isFinite)
        XCTAssertTrue(plan.frames.allSatisfy { $0.minX.isFinite && $0.minY.isFinite && $0.height >= 0 })
    }
}
