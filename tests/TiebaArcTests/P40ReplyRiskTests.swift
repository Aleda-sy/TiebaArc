import XCTest
@testable import TiebaArc

final class P40ReplyRiskTests: XCTestCase {
    func testNewReplyWarnsUnlessPreviouslyAccepted() {
        var state = ReplyRiskState()
        XCTAssertEqual(state.phase(safeMode: false, skipWarning: false), .warning)
        XCTAssertEqual(state.phase(safeMode: false, skipWarning: true), .composer)
        XCTAssertFalse(state.accept())
        XCTAssertEqual(state.phase(safeMode: false, skipWarning: false), .composer)
    }

    func testOnlyExplicitContinuePersistsTheCheckbox() {
        var state = ReplyRiskState()
        state.doNotAskAgain = true
        XCTAssertEqual(state.phase(safeMode: false, skipWarning: false), .warning)
        XCTAssertTrue(state.accept())
        XCTAssertEqual(state.phase(safeMode: false, skipWarning: false), .composer)
    }

    func testSafeModeAlwaysBlocksEvenAfterConsent() {
        var state = ReplyRiskState()
        _ = state.accept()
        XCTAssertEqual(state.phase(safeMode: true, skipWarning: true), .blocked)
    }

    func testOfficialReplyLinksPreserveThreadAndFloor() throws {
        let destination = try XCTUnwrap(OfficialReplyDestination(threadID: 123456, postID: 789))
        XCTAssertEqual(destination.webURL.absoluteString, "https://tieba.baidu.com/p/123456")
        let components = try XCTUnwrap(URLComponents(url: destination.appURL, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "com.baidu.tieba")
        XCTAssertEqual(components.host, "unidispatch")
        XCTAssertEqual(components.path, "/pb")
        let params = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(params["tid"], "123456")
        XCTAssertEqual(params["hightlight_anchor_pid"], "789")
        XCTAssertNil(OfficialReplyDestination(threadID: 0))
    }
}
