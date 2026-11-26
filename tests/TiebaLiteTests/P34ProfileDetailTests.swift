import XCTest
import SwiftProtobuf
@testable import TiebaLite

final class P34ProfileDetailTests: XCTestCase {
    private func account(uid: String = "123") -> Account {
        Account(uid: uid, name: "当前昵称", portrait: "account_portrait",
                bduss: "", stoken: "", tbs: "", zid: "", cookie: "")
    }

    func testUserRouteKeepsLegacyCallAndCarriesImmutableProfileHeader() {
        XCTAssertEqual(AppRoute.user(uid: 123), .user(uid: 123, preview: nil))
        let preview = UserPreview(account: account())
        let route = AppRoute.user(uid: 123, preview: preview)
        guard case .user(let uid, let metadata) = route else { return XCTFail("Expected user route") }
        let identity = UserProfileIdentity(uid: uid, preview: metadata)
        XCTAssertEqual(identity.uid, 123)
        XCTAssertEqual(identity.name, "当前昵称")
        XCTAssertEqual(identity.portrait, "account_portrait")
    }

    func testOwnAccountIsAvailableBeforeLoadingButCannotLeakIntoAnotherUser() {
        let own = UserProfileIdentity(uid: 123, account: account())
        XCTAssertEqual(own.name, "当前昵称")
        XCTAssertEqual(own.portrait, "account_portrait")
        let other = UserProfileIdentity(uid: 456, account: account())
        XCTAssertEqual(other.uid, 456)
        XCTAssertEqual(other.name, "贴吧用户")
        XCTAssertTrue(other.portrait.isEmpty)
    }

    func testSparseProfileDoesNotErasePreviewNameOrPortrait() {
        var user = Tieba_User()
        user.id = 123
        let identity = UserProfileIdentity(uid: 123, preview: UserPreview(nickname: "预览昵称", portrait: "preview"),
                                           user: user)
        XCTAssertEqual(identity.name, "预览昵称")
        XCTAssertEqual(identity.portrait, "preview")
        user.name = "username"
        user.nameShow = "新昵称"
        let updated = UserProfileIdentity(uid: 123, user: user, showBoth: true)
        XCTAssertEqual(updated.name, "新昵称 (@username)")
    }

    func testProfileRejectsMissingAndWrongUserInsteadOfCommittingBlankData() {
        XCTAssertThrowsError(try UserProfileIdentity.validate(.init(), targetUID: 123))
        var response = Tieba_Profile_ProfileResponseData()
        response.user.id = 456
        XCTAssertThrowsError(try UserProfileIdentity.validate(response, targetUID: 123))
        response.user.id = 123
        XCTAssertNoThrow(try UserProfileIdentity.validate(response, targetUID: 123))
        response.user.id = 0
        XCTAssertThrowsError(try UserProfileIdentity.validate(response, targetUID: 123))
        response.user.nameShow = "无 ID 的稀疏资料"
        XCTAssertNoThrow(try UserProfileIdentity.validate(response, targetUID: 123))
    }

    func testForumDetailCommandsMatchAndroidOfficialProtobufInterface() {
        XCTAssertEqual(ForumDetailEndpoints.Endpoint.introduction.path, "/c/f/forum/getforumdetail")
        XCTAssertEqual(ForumDetailEndpoints.Endpoint.introduction.command, 303021)
        XCTAssertEqual(ForumDetailEndpoints.Endpoint.team.path, "/c/f/forum/getBawuInfo")
        XCTAssertEqual(ForumDetailEndpoints.Endpoint.team.command, 301007)
        XCTAssertEqual(ForumDetailEndpoints.Endpoint.levels.path, "/c/f/forum/getLevelInfo")
        XCTAssertEqual(ForumDetailEndpoints.Endpoint.levels.command, 301005)
    }

    func testBawuResponseFieldTwoErrorIsNotAnEmptySuccessfulTeam() throws {
        var response = Tieba_GetBawuInfo_GetBawuInfoResponse()
        response.error.errorCode = 340006
        response.error.errorMsg = "无权查看"
        let decoded = try Tieba_GetBawuInfo_GetBawuInfoResponse(serializedBytes: response.serializedData())
        XCTAssertThrowsError(try ForumDetailEndpoints.team(from: decoded)) { error in
            guard case TiebaAPIError.apiError(let code, let message) = error else { return XCTFail() }
            XCTAssertEqual(code, 340006)
            XCTAssertEqual(message, "无权查看")
        }
        XCTAssertThrowsError(try ForumDetailEndpoints.team(from: .init()))
        response.clearError()
        response.data = .init()
        XCTAssertTrue(try ForumDetailEndpoints.team(from: response).bawuTeamList.isEmpty)
    }

    func testLevelResponseFieldTwoErrorIsNotAnEmptySuccessfulList() throws {
        var response = Tieba_GetLevelInfo_GetLevelInfoResponse()
        response.error.errorCode = 1
        response.error.errorMsg = "等级不可用"
        let decoded = try Tieba_GetLevelInfo_GetLevelInfoResponse(serializedBytes: response.serializedData())
        XCTAssertThrowsError(try ForumDetailEndpoints.levels(from: decoded))
        XCTAssertThrowsError(try ForumDetailEndpoints.levels(from: .init()))
        response.clearError()
        response.data.userLevel = 5
        response.data.levelName = "正式会员"
        XCTAssertEqual(try ForumDetailEndpoints.levels(from: response).levelName, "正式会员")
    }

    func testBawuNavigationUsesNumericUserIDAndRetainsPortraitOnlyAsPreview() throws {
        var user = Tieba_BawuRoleInfoPub()
        user.userID = 987
        user.userName = "manager"
        user.nameShow = "吧主昵称"
        user.portrait = "tb.1.not-a-numeric-uid"
        let route = try XCTUnwrap(ForumDetailPresentation.userRoute(user))
        guard case .user(let uid, let preview) = route else { return XCTFail() }
        XCTAssertEqual(uid, 987)
        XCTAssertEqual(preview?.nickname, "吧主昵称")
        XCTAssertEqual(preview?.portrait, "tb.1.not-a-numeric-uid")
        user.userID = 0
        XCTAssertNil(ForumDetailPresentation.userRoute(user))
    }

    func testLevelTitlesSortAndDeduplicateWithoutInventingMissingLevels() {
        var first = Tieba_LevelInfo()
        first.id = 1
        first.name = "新手"
        first.score = 0
        var third = first
        third.id = 3
        third.name = "会员"
        third.score = 50
        var invalid = first
        invalid.id = 0
        let levels = ForumDetailPresentation.levels([third, first, third, invalid])
        XCTAssertEqual(levels.map(\.id), [1, 3])
        XCTAssertEqual(levels.map(\.name), ["新手", "会员"])
        XCTAssertEqual(levels.map(\.score), [0, 50])
    }
}
