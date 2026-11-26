import XCTest
import UIKit
@testable import TiebaArc

final class P36NavigationTests: XCTestCase {
    func testCompactPushHidesNativeTabBarButRegularPushDoesNot() {
        XCTAssertTrue(NativeNavigationPolicy.hidesBottomBar(isRoot: false, regularWidth: false))
        XCTAssertFalse(NativeNavigationPolicy.hidesBottomBar(isRoot: false, regularWidth: true))
        XCTAssertFalse(NativeNavigationPolicy.hidesBottomBar(isRoot: true, regularWidth: false))
        XCTAssertFalse(NativeNavigationPolicy.hidesBottomBar(isRoot: true, regularWidth: true))
    }

    @MainActor
    func testNativeNavigationRetainsSeparateStacksAndPreservesPopGesture() {
        let firstRoot = UIViewController(), secondRoot = UIViewController()
        let first = TiebaNavigationController(rootViewController: firstRoot)
        let second = TiebaNavigationController(rootViewController: secondRoot)
        first.loadViewIfNeeded()
        let gesture = first.interactivePopGestureRecognizer
        let delegate = gesture?.delegate
        let detail = UIViewController()
        detail.hidesBottomBarWhenPushed = NativeNavigationPolicy.hidesBottomBar(
            isRoot: false, regularWidth: false)
        first.pushViewController(detail, animated: false)
        XCTAssertTrue(detail.hidesBottomBarWhenPushed)
        XCTAssertEqual(first.viewControllers.count, 2)
        XCTAssertEqual(second.viewControllers.count, 1)
        XCTAssertTrue(second.topViewController === secondRoot)
        XCTAssertTrue(first.interactivePopGestureRecognizer === gesture)
        XCTAssertTrue(first.interactivePopGestureRecognizer?.delegate === delegate)
        first.popViewController(animated: false)
        XCTAssertTrue(first.topViewController === firstRoot)
        XCTAssertFalse(firstRoot.hidesBottomBarWhenPushed)
    }

    func testPrimaryDeepLinksAndCompatibilityAliasShareTheSameParser() {
        for scheme in ["tiebaarc", "tblite", "TIEBAARC"] {
            XCTAssertEqual(TiebaLinkParser.parse("\(scheme)://thread/123456"), .thread(123456))
            XCTAssertEqual(TiebaLinkParser.parse("\(scheme)://forum/%E6%96%B0%E7%99%BE%E5%90%88"), .forum("新百合"))
            XCTAssertEqual(TiebaLinkParser.parse("分享给你 \(scheme)://thread/123456。"), .thread(123456))
        }
        XCTAssertNil(TiebaLinkParser.parse("pretiebaarc://thread/123456"))
        XCTAssertNil(TiebaLinkParser.parse("tiebaarc://thread/0"))
        XCTAssertNil(TiebaLinkParser.parse("tiebaarc://forum/"))
    }
}
