import XCTest
@testable import TiebaArc

final class FloorDetailReplyTargetTests: XCTestCase {
    func testHostPostTapTargetsTheFloorAuthorWithoutSubPost() {
        let target = FloorDetailReplyTarget.host(postId: 42, authorName: "楼主")

        XCTAssertEqual(target.postId, 42)
        XCTAssertEqual(target.subPostId, 0)
        XCTAssertEqual(target.hint, "回复 @楼主")
    }

    func testSubPostTapTargetsThatSubPostAndAuthor() {
        let target = FloorDetailReplyTarget.subPost(postId: 42, subPostId: 99, authorName: "评论者")

        XCTAssertEqual(target.postId, 42)
        XCTAssertEqual(target.subPostId, 99)
        XCTAssertEqual(target.hint, "回复 @评论者")
    }
}
