import XCTest
@testable import TiebaArc

final class P48AccountListLoadTests: XCTestCase {
    func testCompletedLoadSkipsSameAccountAndResetsOnlyWhenAccountChanges() {
        var state = AccountScopedLoadState()

        XCTAssertTrue(state.beginLoad(uid: "account-a"))
        XCTAssertFalse(state.hasLoaded)
        state.finishLoad(uid: "account-a")
        XCTAssertTrue(state.hasLoaded)

        XCTAssertFalse(state.beginLoad(uid: "account-a"))
        XCTAssertEqual(state.loadedUID, "account-a")

        XCTAssertTrue(state.beginLoad(uid: "account-b"))
        XCTAssertEqual(state.loadedUID, "account-b")
        XCTAssertFalse(state.hasLoaded)
        state.finishLoad(uid: "account-b")

        XCTAssertTrue(state.beginLoad(uid: "account-a"))
        XCTAssertEqual(state.loadedUID, "account-a")
    }

    func testInterruptedLoadCanRetryForTheSameAccount() {
        var state = AccountScopedLoadState()

        XCTAssertTrue(state.beginLoad(uid: "account-a"))
        XCTAssertTrue(state.beginLoad(uid: "account-a"))
        state.finishLoad(uid: "account-a")
        XCTAssertTrue(state.hasLoaded)
        XCTAssertFalse(state.beginLoad(uid: "account-a"))
    }

    func testCompletionFromAnOldAccountCannotMarkNewAccountAsLoaded() {
        var state = AccountScopedLoadState()

        XCTAssertTrue(state.beginLoad(uid: "account-a"))
        XCTAssertTrue(state.beginLoad(uid: "account-b"))
        state.finishLoad(uid: "account-a")

        XCTAssertFalse(state.hasLoaded)
        XCTAssertEqual(state.loadedUID, "account-b")
    }
}
