import XCTest
@testable import TiebaArc

final class ThreadLevelBadgeStyleTests: XCTestCase {
    func testLevelGroupsFollowClassicTiebaRanges() {
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 1), .green)
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 3), .green)
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 4), .blue)
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 9), .blue)
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 10), .gold)
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 15), .gold)
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 16), .highlight)
        XCTAssertEqual(ThreadLevelBadgeStyle.group(for: 30), .highlight)
    }

    func testNonPositiveLevelsHaveNoBadgeColorGroup() {
        XCTAssertNil(ThreadLevelBadgeStyle.group(for: 0))
        XCTAssertNil(ThreadLevelBadgeStyle.group(for: -1))
    }
}
