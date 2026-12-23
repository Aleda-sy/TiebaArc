import XCTest
@testable import TiebaArc

final class P72AuthorBadgeTests: XCTestCase {
    private func user(id: Int64, isBawu: Int32 = 0, bawuType: String = "",
                      isManager: Int32 = 0) -> Tieba_User {
        var value = Tieba_User()
        value.id = id
        value.name = "user_\(id)"
        value.nameShow = "用户\(id)"
        value.isBawu = isBawu
        value.bawuType = bawuType
        value.isManager = isManager
        return value
    }

    func testManagerTypeRendersAsForumManager() {
        XCTAssertEqual(ThreadAuthorBadge.forumRole(of: user(id: 1, isBawu: 1, bawuType: "manager")),
                       .forumManager)
    }

    func testNonManagerBawuTypeRendersAsAssistant() {
        XCTAssertEqual(ThreadAuthorBadge.forumRole(of: user(id: 1, isBawu: 1, bawuType: "assist")),
                       .forumAssistant)
        XCTAssertEqual(ThreadAuthorBadge.forumRole(of: user(id: 1, isBawu: 1, bawuType: "")),
                       .forumAssistant)
    }

    func testStaleBawuTypeWithoutFlagIsNotAModerator() {
        // 与上游一致：is_bawu 为 0 时残留 bawu_type 也不标身份
        XCTAssertNil(ThreadAuthorBadge.forumRole(of: user(id: 1, bawuType: "manager")))
        XCTAssertNil(ThreadAuthorBadge.forumRole(of: user(id: 1, bawuType: "assist")))
        XCTAssertNil(ThreadAuthorBadge.forumRole(of: user(id: 1, isManager: 1)))
        XCTAssertNil(ThreadAuthorBadge.forumRole(of: user(id: 1)))
    }

    func testThreadAuthorBadgeUsesResolvedAuthorID() {
        XCTAssertEqual(
            ThreadAuthorBadge.resolve(author: user(id: 7), threadAuthorID: 7),
            [.threadAuthor]
        )
        // 服务端只给 author_id 时仍应识别为楼主
        XCTAssertEqual(
            ThreadAuthorBadge.resolve(author: user(id: 0), threadAuthorID: 7, authorID: 7),
            [.threadAuthor]
        )
        XCTAssertEqual(ThreadAuthorBadge.resolve(author: user(id: 8), threadAuthorID: 7), [])
        XCTAssertEqual(ThreadAuthorBadge.resolve(author: user(id: 8), threadAuthorID: 0), [])
    }

    func testThreadAuthorAndModeratorBadgesCombineInOrder() {
        let badges = ThreadAuthorBadge.resolve(
            author: user(id: 7, isBawu: 1, bawuType: "manager"), threadAuthorID: 7)
        XCTAssertEqual(badges, [.threadAuthor, .forumManager])
        XCTAssertEqual(badges.map(\.title), ["楼主", "吧主"])
    }

    func testBadgeTitlesMatchUpstreamWording() {
        XCTAssertEqual(ThreadAuthorBadge.threadAuthor.title, "楼主")
        XCTAssertEqual(ThreadAuthorBadge.forumManager.title, "吧主")
        XCTAssertEqual(ThreadAuthorBadge.forumAssistant.title, "小吧主")
    }

    func testResolvedAuthorKeepsModeratorFieldsFromUserList() {
        var known = user(id: 41, isBawu: 1, bawuType: "manager")
        known.levelID = 12
        var inline = Tieba_User()
        inline.id = 41

        let merged = AuthorResolver.resolve(inline, id: 41, users: [41: known])

        XCTAssertEqual(merged.isBawu, 1)
        XCTAssertEqual(merged.bawuType, "manager")
        XCTAssertEqual(ThreadAuthorBadge.forumRole(of: merged), .forumManager)
    }
}
