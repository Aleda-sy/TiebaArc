import XCTest
import SwiftProtobuf
@testable import TiebaArc

final class P36ThreadTests: XCTestCase {
    func testHotFirstPageUsesOneInsteadOfAndroidZeroSentinel() throws {
        let request = TiebaEndpoints.pbPageRequest(account: nil, threadId: 11229915076,
                                                   page: 0, sortType: 2)
        let decoded = try Tieba_PbPage_PbPageRequest(serializedBytes: request.serializedData())
        XCTAssertEqual(decoded.data.kz, 11229915076)
        XCTAssertEqual(decoded.data.r, 2)
        XCTAssertEqual(decoded.data.pn, 1)
        XCTAssertEqual(decoded.data.floorSortType, 1)
        XCTAssertEqual(decoded.data.isCommReverse, 0)
    }

    func testChronologicalSortsKeepTheirExistingFirstPageSentinel() {
        for sort in [Int32(0), Int32(1)] {
            let request = TiebaEndpoints.pbPageRequest(account: nil, threadId: 10,
                                                       page: 0, sortType: sort)
            XCTAssertEqual(request.data.r, sort)
            XCTAssertEqual(request.data.pn, 0)
        }
    }

    func testHotLaterPagesAndAuthorFilterRemainIndependent() {
        let request = TiebaEndpoints.pbPageRequest(account: nil, threadId: 10,
                                                   page: 3, rn: 30, forumId: 20,
                                                   seeLz: true, sortType: 2, postId: 40)
        XCTAssertEqual(request.data.pn, 3)
        XCTAssertEqual(request.data.r, 2)
        XCTAssertEqual(request.data.lz, 1)
        XCTAssertEqual(request.data.rn, 30)
        XCTAssertEqual(request.data.forumID, 20)
        XCTAssertEqual(request.data.pid, 40)
    }

    func testHotOrderRestoresOnlyKnownFloorsAndRetainsLoadedFirstFloor() {
        // Public tid 11229915076 returned these first hot IDs on 2026-11-26.
        // Its hot payload omitted reply floor fields; the ascending response supplied them.
        var data = Tieba_PbPage_PbPageResponseData()
        data.postList = [post(154181912138, floor: 1),
                         post(154182364520), post(154182768947), post(154182141692)]
        var firstFloor = post(154181912138, floor: 1)
        firstFloor.title = "已加载的首楼"
        let result = ThreadReplyFilter.posts(
            from: data, pinFirstFloor: true,
            knownFloors: [154182364520: 5, 154182768947: 17, 154182141692: 3],
            retainingFirstFloor: firstFloor)
        XCTAssertEqual(result.map(\.id), [154181912138, 154182364520, 154182768947, 154182141692])
        XCTAssertEqual(result.map(\.floor), [1, 5, 17, 3])
        XCTAssertEqual(result.first?.title, "已加载的首楼")
    }

    func testUnseenHotRepliesDoNotInventFloorNumbersFromRank() {
        var data = Tieba_PbPage_PbPageResponseData()
        data.postList = [post(50), post(17), post(3)]
        let result = ThreadReplyFilter.posts(from: data, pinFirstFloor: false,
                                             knownFloors: [17: 17])
        XCTAssertEqual(result.map(\.id), [50, 17, 3])
        XCTAssertEqual(result.map(\.floor), [0, 17, 0])
    }

    func testFilterResponseWithoutFirstFloorKeepsLoadedFirstFloor() {
        var data = Tieba_PbPage_PbPageResponseData()
        data.postList = [post(30, floor: 30)]
        let result = ThreadReplyFilter.posts(from: data, pinFirstFloor: true,
                                             retainingFirstFloor: post(1, floor: 1))
        XCTAssertEqual(result.map(\.id), [1, 30])
    }

    private func post(_ id: UInt64, floor: UInt32 = 0) -> Tieba_Post {
        var value = Tieba_Post()
        value.id = id
        value.floor = floor
        return value
    }
}
