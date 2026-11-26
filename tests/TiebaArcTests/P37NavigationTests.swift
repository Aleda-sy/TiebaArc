import XCTest
import UIKit
@testable import TiebaArc

final class P37NavigationTests: XCTestCase {
    func testReturningBarAvoidsTheFirstQuarterAndFadesContinuously() {
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0.15), 0)
        XCTAssertEqual(NativeTabBarFade.returnAlpha(progress: 0.25), 0)
        let middle = NativeTabBarFade.returnAlpha(progress: 0.4)
        XCTAssertGreaterThan(middle, 0)
        XCTAssertLessThan(middle, 0.2)
        XCTAssertGreaterThan(NativeTabBarFade.returnAlpha(progress: 0.75), middle)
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

    func testForumHeroKeepsTheUpperImageClearAndLimitsBlurToTheBottom() {
        XCTAssertEqual(ForumHeroLayout.blurStart, 0.55)
        XCTAssertEqual(ForumHeroLayout.blurOpacity(at: 0), 0)
        XCTAssertEqual(ForumHeroLayout.blurOpacity(at: 0.54), 0)
        XCTAssertGreaterThan(ForumHeroLayout.blurOpacity(at: 0.8), 0)
        XCTAssertEqual(ForumHeroLayout.blurOpacity(at: 1), 1)
        XCTAssertEqual(ForumHeroLayout.stretch(for: -120), 0)
        XCTAssertEqual(ForumHeroLayout.stretch(for: 48), 48)
    }
}
