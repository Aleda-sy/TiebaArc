import XCTest
@testable import TiebaLite

final class P35DockTests: XCTestCase {
    @MainActor
    func testPathDrivesFirstFrameWithoutWaitingForDestinationRegistration() {
        let dock = BottomDockState()
        let thread = AppRoute.thread(id: 123, title: "预览", forumId: 1)
        XCTAssertEqual(dock.mode(tab: 0, route: nil, safeMode: false), .tabs)
        XCTAssertEqual(dock.mode(tab: 0, route: thread, safeMode: false), .thread(123))
        XCTAssertEqual(dock.controls(tab: 0, route: thread)?.threadID, 123)
        XCTAssertEqual(dock.controls(tab: 0, route: thread)?.postID, 0)
        dock.showThread(tab: 0, owner: UUID(), controls: controls(456), presented: false)
        XCTAssertEqual(dock.mode(tab: 0, route: thread, safeMode: false), .thread(123))
        XCTAssertEqual(dock.controls(tab: 0, route: thread)?.threadID, 123)
        XCTAssertEqual(dock.mode(tab: 0, route: .forum("新百合"), safeMode: false), .hidden)
        XCTAssertEqual(dock.mode(tab: 0, route: .settingsPage(.theme), safeMode: false), .hidden)
        XCTAssertEqual(dock.mode(tab: 0, route: thread, safeMode: true), .hidden)
        dock.showThread(tab: 0, owner: UUID(), controls: nil, presented: false, threadID: 123)
        XCTAssertEqual(dock.mode(tab: 0, route: thread, safeMode: false), .hidden)
    }

    @MainActor
    func testRootSecondaryThreadAndSafetyModes() {
        let dock = BottomDockState()
        let owner = UUID()
        XCTAssertEqual(dock.mode(tab: 0, isRoot: true, safeMode: false), .tabs)
        XCTAssertEqual(dock.mode(tab: 0, isRoot: false, safeMode: false), .hidden)
        dock.showThread(tab: 0, owner: owner, controls: controls(123), presented: false)
        XCTAssertEqual(dock.mode(tab: 0, isRoot: false, safeMode: false), .thread(123))
        XCTAssertEqual(dock.mode(tab: 0, isRoot: false, safeMode: true), .hidden)
        dock.hide(tab: 0, owner: UUID())
        XCTAssertEqual(dock.mode(tab: 0, isRoot: false, safeMode: false), .hidden)
    }

    @MainActor
    func testModalAndKeyboardPreserveDockModeAndSourceInset() {
        let dock = BottomDockState()
        let owner = UUID()
        let modal = UUID()
        dock.showThread(tab: 1, owner: owner, controls: controls(456), presented: false)
        dock.setModal(true, owner: modal)
        XCTAssertTrue(dock.isSuppressed(tab: 1))
        XCTAssertEqual(dock.mode(tab: 1, isRoot: false, safeMode: false), .thread(456))
        dock.keyboardVisible = true
        dock.setModal(false, owner: modal)
        XCTAssertTrue(dock.isSuppressed(tab: 1))
        dock.keyboardVisible = false
        XCTAssertFalse(dock.isSuppressed(tab: 1))
        dock.showThread(tab: 1, owner: owner, controls: controls(456), presented: true)
        XCTAssertTrue(dock.isSuppressed(tab: 1))
    }

    @MainActor
    func testOldDestinationCannotClearNewOwnerAndTabsAreIsolated() {
        let dock = BottomDockState()
        let old = UUID()
        let current = UUID()
        dock.showThread(tab: 0, owner: old, controls: controls(1), presented: false)
        dock.showThread(tab: 0, owner: current, controls: controls(2), presented: false)
        dock.updateThread(tab: 0, owner: old, controls: controls(1), presented: true)
        dock.clear(tab: 0, owner: old)
        XCTAssertEqual(dock.controls(tab: 0)?.threadID, 2)
        XCTAssertFalse(dock.isSuppressed(tab: 0))
        XCTAssertNil(dock.controls(tab: 1))
        dock.clear(tab: 0, owner: current)
        XCTAssertNil(dock.controls(tab: 0))
    }

    @MainActor
    func testModalOwnersAreBalancedAndAccountResetClearsState() {
        let dock = BottomDockState()
        let first = UUID(), second = UUID()
        dock.setModal(true, owner: first)
        dock.setModal(true, owner: second)
        dock.setModal(false, owner: first)
        XCTAssertTrue(dock.isSuppressed(tab: 0))
        dock.showThread(tab: 0, owner: first, controls: controls(1), presented: false)
        dock.reset()
        XCTAssertFalse(dock.isSuppressed(tab: 0))
        XCTAssertEqual(dock.mode(tab: 0, isRoot: false, safeMode: false), .hidden)
    }

    @MainActor
    private func controls(_ id: Int64) -> BottomDockThread {
        BottomDockThread(threadID: id, postID: id + 10, isLiked: false, count: 0, reply: {})
    }
}
