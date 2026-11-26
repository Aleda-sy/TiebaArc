import XCTest
import UIKit
@testable import TiebaArc

final class P37NavigationTests: XCTestCase {
    func testReturningBarWaitsUntilTheReplyBarAndDepartingPageHaveCleared() {
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0.15), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0.25), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0.4), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0.75), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0.82), 0)
        let late = NativeTabBarFade.returnAlpha(progress: 0.89)
        XCTAssertGreaterThan(late, 0)
        XCTAssertLessThan(late, 1)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 1), 1)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: -1), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 2), 1)
    }

    func testCompletionAndCancellationRestoreTheControllerThatActuallyRemains() {
        XCTAssertEqual(NativeTabBarFade.finalAlpha(showingRoot: true, regularWidth: false), 1)
        XCTAssertEqual(NativeTabBarFade.finalAlpha(showingRoot: false, regularWidth: false), 0)
        XCTAssertEqual(NativeTabBarFade.finalAlpha(showingRoot: false, regularWidth: true), 1)
    }

    func testInteractiveReleaseContinuesFromTheDisplayedAlphaAndCancellationRetracts() {
        let start = NativeTabBarFade.returnAlpha(progress: 0.4)
        XCTAssertEqual(NativeTabBarFade.settlingAlpha(from: start, to: 0, progress: 0), start)
        XCTAssertEqual(NativeTabBarFade.settlingAlpha(from: start, to: 0, progress: 0.5), start / 2,
                       accuracy: 0.0001)
        XCTAssertEqual(NativeTabBarFade.settlingAlpha(from: start, to: 0, progress: 1), 0)
        XCTAssertEqual(NativeTabBarFade.settlingAlpha(from: start, to: 1, progress: 1), 1)
    }

    @MainActor
    func testNavigationDelegateDoesNotReplaceTheSystemPopGestureDelegate() {
        let controller = TiebaNavigationController(rootViewController: UIViewController())
        controller.loadViewIfNeeded()
        let gesture = controller.interactivePopGestureRecognizer
        let original = gesture?.delegate
        XCTAssertTrue(controller.delegate === controller)
        let detail = UIViewController()
        detail.hidesBottomBarWhenPushed = true
        controller.pushViewController(detail, animated: false)
        controller.popViewController(animated: false)
        XCTAssertTrue(controller.interactivePopGestureRecognizer === gesture)
        XCTAssertTrue(gesture?.delegate === original)
    }

    func testBothDirectionsNeverShowReplyAndMainBarsTogether() {
        for step in 0...1000 {
            let progress = CGFloat(step) / 1000
            XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: progress)
                           * NativeTabBarFade.replyAlpha(returnProgress: progress), 0,
                           accuracy: 0.0001)
            XCTAssertEqual(NativeTabBarFade.pushAlpha(progress: progress)
                           * NativeTabBarFade.arrivingReplyAlpha(pushProgress: progress), 0,
                           accuracy: 0.0001)
        }
    }

    func testCancelledReturnRestoresReplyAndLeavesNoMainBar() {
        for step in 0...100 {
            let progress = NativeTabBarFade.settlingAlpha(from: 0.4, to: 0,
                                                        progress: CGFloat(step) / 100)
            XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: progress), 0)
        }
        XCTAssertEqual(NativeTabBarFade.replyAlpha(returnProgress: 0), 1)
        XCTAssertEqual(NativeTabBarFade.replyAlpha(returnProgress: 0.25), 0)
    }

    @MainActor
    func testReplyTransitionRestoresWithoutChangingItsSurfaceIdentity() {
        let state = PageBottomBarTransition()
        state.opacity = 0
        state.offset = 14
        state.show()
        XCTAssertEqual(state.opacity, 1)
        XCTAssertEqual(state.offset, 0)
    }
}
