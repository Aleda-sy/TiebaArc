import XCTest
@testable import TiebaLite

final class P33MenuTests: XCTestCase {
    private struct Reason {
        let id: UInt32
        let title: String
        var extra = ""
    }

    private func items(_ reasons: [Reason]) -> [FeedFeedbackMenu.Item] {
        FeedFeedbackMenu.recommendationItems(from: reasons, id: \.id, title: \.title)
    }

    func testReasonsDeduplicateByIDAndNormalizedTitleInServerOrder() {
        let reasons = [
            Reason(id: 1, title: "内容质量差", extra: "first"),
            Reason(id: 1, title: "另一种理由", extra: "duplicate ID"),
            Reason(id: 2, title: " 内容 质量差！", extra: "duplicate title"),
            Reason(id: 3, title: "看过类似内容", extra: "last")
        ]
        let result = items(reasons)
        XCTAssertEqual(result.map(\.id), [1, 3])
        XCTAssertEqual(result.map(\.sourceIndex), [0, 3])
        XCTAssertEqual(reasons[result[0].sourceIndex].extra, "first")
    }

    func testForumAndAuthorBlockingReasonsAreFiltered() {
        let reasons = [
            Reason(id: 1, title: "屏蔽贴吧"),
            Reason(id: 2, title: "不想看该吧"),
            Reason(id: 3, title: "屏蔽该作者"),
            Reason(id: 4, title: "拉黑用户"),
            Reason(id: 5, title: "对这个吧不感兴趣"),
            Reason(id: 6, title: "不再推荐此人的内容"),
            Reason(id: 7, title: "不喜欢这类内容"),
            Reason(id: 8, title: "看过类似内容")
        ]
        XCTAssertEqual(items(reasons).map(\.id), [7, 8])
    }

    func testIDSevenHasNoAssumedBlockingMeaning() {
        XCTAssertEqual(items([Reason(id: 7, title: "内容质量差")]).map(\.id), [7])
    }

    func testLiveNamedForumAndAuthorActionsAreFilteredWithoutDroppingContentReasons() {
        let reasons = [
            Reason(id: 1, title: "屏蔽：蓝色星原旅谣吧"),
            Reason(id: 2, title: "屏蔽：松子 beat"),
            Reason(id: 3, title: "不再推荐来自蓝色星原旅谣吧的内容"),
            Reason(id: 4, title: "低质水贴", extra: "retained")
        ]
        let result = FeedFeedbackMenu.recommendationItems(
            from: reasons, id: \.id, title: \.title,
            forumName: "蓝色星原旅谣", authorNames: ["松子beat"])
        XCTAssertEqual(result.map(\.id), [4])
        XCTAssertEqual(reasons[result[0].sourceIndex].extra, "retained")
        XCTAssertEqual(FeedFeedbackMenu.recommendationItems(
            from: [Reason(id: 9, title: "不喜欢广告软文")], id: \.id, title: \.title,
            forumName: "广告").map(\.id), [9])
    }

    func testEmptyTitlesHaveOneNonemptyFallback() {
        let result = items([
            Reason(id: 1, title: " \n\t"),
            Reason(id: 2, title: "！…"),
            Reason(id: 3, title: "不感兴趣"),
            Reason(id: 4, title: "  不喜欢  这类内容 \n")
        ])
        XCTAssertEqual(result.map(\.title), ["不感兴趣", "不喜欢 这类内容"])
        XCTAssertTrue(result.allSatisfy { !$0.title.isEmpty })
    }

    func testNoSubmenuItemsRemainWhenAllReasonsDuplicateBlockingActions() {
        XCTAssertTrue(items([
            Reason(id: 1, title: "屏蔽此吧"),
            Reason(id: 2, title: "不想看用户")
        ]).isEmpty)
        XCTAssertTrue(items([]).isEmpty)
    }
}
