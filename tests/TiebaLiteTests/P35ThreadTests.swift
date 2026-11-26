import XCTest
@testable import TiebaLite

final class P35ThreadTests: XCTestCase {
    func testReplyOrderUsesAndroidPbPageWireValues() {
        XCTAssertEqual(ThreadReplyOrder.ascending.rawValue, 0)
        XCTAssertEqual(ThreadReplyOrder.descending.rawValue, 1)
        XCTAssertEqual(ThreadReplyOrder.hot.rawValue, 2)
    }

    func testAuthorAndOrderSelectionsProduceSixIndependentFilters() {
        let filters = [false, true].flatMap { onlyAuthor in
            ThreadReplyOrder.allCases.map { ThreadReplyFilter(onlyAuthor: onlyAuthor, order: $0) }
        }
        XCTAssertEqual(Set(filters).count, 6)
        XCTAssertEqual(ThreadReplyFilter().order, .ascending)
        XCTAssertFalse(ThreadReplyFilter().onlyAuthor)
    }

    func testFirstFloorStaysBeforeDescendingRepliesWithoutReorderingThem() {
        var data = Tieba_PbPage_PbPageResponseData()
        data.postList = [post(30, floor: 30), post(20, floor: 20), post(1, floor: 1)]
        let result = ThreadReplyFilter.posts(from: data, pinFirstFloor: true)
        XCTAssertEqual(result.map(\.id), [1, 30, 20])
    }

    func testSeparateFirstFloorIsNormalizedAndInsertedForHotReplies() {
        var data = Tieba_PbPage_PbPageResponseData()
        data.postList = [post(8, floor: 8), post(3, floor: 3), post(8, floor: 8)]
        data.firstFloorPost = post(1, floor: 0)
        data.thread.author.id = 45
        data.thread.author.nameShow = "楼主"
        let result = ThreadReplyFilter.posts(from: data, pinFirstFloor: true)
        XCTAssertEqual(result.map(\.id), [1, 8, 3])
        XCTAssertEqual(result.first?.floor, 1)
        XCTAssertEqual(result.first?.authorID, 45)
        XCTAssertEqual(result.first?.author.nameShow, "楼主")
    }

    func testJumpedPagesDoNotInjectAFirstFloorOutsideTheirPage() {
        var data = Tieba_PbPage_PbPageResponseData()
        data.postList = [post(15, floor: 15), post(16, floor: 16)]
        data.firstFloorPost = post(1, floor: 1)
        XCTAssertEqual(ThreadReplyFilter.posts(from: data, pinFirstFloor: false).map(\.id), [15, 16])
    }

    private func post(_ id: UInt64, floor: UInt32) -> Tieba_Post {
        var value = Tieba_Post()
        value.id = id
        value.floor = floor
        return value
    }
}
