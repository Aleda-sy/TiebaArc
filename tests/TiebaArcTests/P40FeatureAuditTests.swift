import XCTest
@testable import TiebaArc

final class P40FeatureAuditTests: XCTestCase {
    func testProfileDraftPreservesPreviouslyUnloadedFields() {
        var user = Tieba_User()
        user.name = "username"
        user.nameShow = "昵称"
        user.intro = "原来的简介"
        user.sex = 2
        user.birthdayInfo.birthdayTime = 946_684_800
        user.birthdayInfo.birthdayShowStatus = 1

        var draft = ProfileEditDraft(user: user)
        XCTAssertEqual(draft.nickName, "昵称")
        draft.nickName = "新昵称"
        XCTAssertEqual(draft.intro, "原来的简介")
        XCTAssertEqual(draft.sex, 2)
        XCTAssertEqual(draft.birthdayTime, 946_684_800)
        XCTAssertTrue(draft.birthdayShowStatus)
    }

    func testSingleChoiceReplacesPreviousOptionAndAllowsDeselecting() {
        let selected = PollSelection.toggling(2, in: [1], allowsMultiple: false)
        XCTAssertEqual(selected, [2])
        XCTAssertEqual(PollSelection.toggling(2, in: selected, allowsMultiple: false), [])
    }

    func testMultipleChoiceKeepsOtherOptionsWhenToggling() {
        let selected = PollSelection.toggling(2, in: [1], allowsMultiple: true)
        XCTAssertEqual(selected, [1, 2])
        XCTAssertEqual(PollSelection.toggling(2, in: selected, allowsMultiple: true), [1])
    }
}
