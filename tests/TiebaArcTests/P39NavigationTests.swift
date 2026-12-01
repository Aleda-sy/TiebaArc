import XCTest
import UIKit
import SwiftUI
@testable import TiebaArc

final class P39NavigationTests: XCTestCase {
    func testOnlyIOS17CompactDetailsUseLegacyBottomBarHiding() {
        XCTAssertTrue(NativeNavigationPolicy.usesLegacyHiding(isRoot: false, regularWidth: false,
                                                             supportsVisibilityAPI: false))
        XCTAssertFalse(NativeNavigationPolicy.usesLegacyHiding(isRoot: false, regularWidth: false,
                                                              supportsVisibilityAPI: true))
        for supportsAPI in [false, true] {
            XCTAssertFalse(NativeNavigationPolicy.usesLegacyHiding(isRoot: false, regularWidth: true,
                                                                  supportsVisibilityAPI: supportsAPI))
            XCTAssertFalse(NativeNavigationPolicy.usesLegacyHiding(isRoot: true, regularWidth: false,
                                                                  supportsVisibilityAPI: supportsAPI))
        }
    }

    @MainActor
    func testOfficialBarVisibilityRestoresThroughTheNativeAPI() {
        guard #available(iOS 18, *) else { return }
        let root = UIViewController()
        let navigation = TiebaNavigationController(rootViewController: root)
        let container = UITabBarController()
        container.viewControllers = [navigation]
        container.loadViewIfNeeded()
        navigation.loadViewIfNeeded()
        container.traitOverrides.horizontalSizeClass = .compact
        let coordinator = NativeTabBarTransitionCoordinator()
        coordinator.prepare(in: navigation, showing: UIViewController(), animated: false)
        XCTAssertTrue(container.isTabBarHidden)
        coordinator.prepare(in: navigation, showing: root, animated: false)
        XCTAssertFalse(container.isTabBarHidden)
        XCTAssertEqual(container.tabBar.alpha, 1)
    }

    @MainActor
    func testCancelledInteractivePopRestoresHiddenTabBar() {
        guard #available(iOS 18, *) else { return }
        let root = UIViewController()
        let detail = UIViewController()
        let navigation = TiebaNavigationController(rootViewController: root)
        let container = UITabBarController()
        container.viewControllers = [navigation]
        container.loadViewIfNeeded()
        navigation.loadViewIfNeeded()
        navigation.pushViewController(detail, animated: false)
        container.setTabBarHidden(false, animated: false)

        NativeTabBarTransitionCoordinator().handleInteractionChange(
            isCancelled: true,
            in: navigation
        )

        XCTAssertTrue(container.isTabBarHidden)
    }

    @MainActor
    func testCompletedInteractivePopKeepsTabBarVisible() {
        guard #available(iOS 18, *) else { return }
        let root = UIViewController()
        let detail = UIViewController()
        let navigation = TiebaNavigationController(rootViewController: root)
        let container = UITabBarController()
        container.viewControllers = [navigation]
        container.loadViewIfNeeded()
        navigation.loadViewIfNeeded()
        navigation.pushViewController(detail, animated: false)
        container.setTabBarHidden(false, animated: false)

        NativeTabBarTransitionCoordinator().handleInteractionChange(
            isCancelled: false,
            in: navigation
        )

        XCTAssertFalse(container.isTabBarHidden)
    }

    @MainActor
    func testCancelledInteractivePopKeepsRegularWidthTabBarVisible() {
        guard #available(iOS 18, *) else { return }
        let root = UIViewController()
        let detail = UIViewController()
        let navigation = TiebaNavigationController(rootViewController: root)
        let container = UITabBarController()
        container.viewControllers = [navigation]
        container.loadViewIfNeeded()
        navigation.loadViewIfNeeded()
        navigation.traitOverrides.horizontalSizeClass = .regular
        navigation.pushViewController(detail, animated: false)
        container.setTabBarHidden(false, animated: false)

        NativeTabBarTransitionCoordinator().handleInteractionChange(
            isCancelled: true,
            in: navigation
        )

        XCTAssertFalse(container.isTabBarHidden)
    }

    @MainActor
    func testRegularNavigationUsesLeadingTitleAndPreservesNativePopGesture() {
        let root = TiebaHostingController(rootView: AnyView(Text("root")))
        let navigation = TiebaNavigationController(rootViewController: root)
        navigation.loadViewIfNeeded()
        root.loadViewIfNeeded()
        root.traitOverrides.horizontalSizeClass = .regular
        root.viewWillLayoutSubviews()
        XCTAssertEqual(root.navigationItem.style, .editor)
        XCTAssertTrue(root.navigationItem.leftItemsSupplementBackButton)
        let gesture = navigation.interactivePopGestureRecognizer
        let original = gesture?.delegate
        navigation.pushViewController(UIViewController(), animated: false)
        navigation.popViewController(animated: false)
        XCTAssertTrue(navigation.interactivePopGestureRecognizer === gesture)
        XCTAssertTrue(gesture?.delegate === original)
        root.traitOverrides.horizontalSizeClass = .compact
        root.viewWillLayoutSubviews()
        XCTAssertEqual(root.navigationItem.style, .navigator)
    }

    @MainActor
    func testTabCrossfadeIsShortAndHonorsReduceMotion() {
        XCTAssertEqual(NativeTabCrossfade.duration(reduceMotion: false), 0.16)
        XCTAssertEqual(NativeTabCrossfade.duration(reduceMotion: true), 0)
    }
    @MainActor
    func testReturningBarDefersRevealOnlyWhenRememberedAndRetainsAcrossCancelledPop() {
        let retention = NativeTabBarAppearanceRetention()
        XCTAssertFalse(retention.shouldDeferReveal)
        retention.remember(shouldDeferReveal: false)
        XCTAssertFalse(retention.shouldDeferReveal)
        retention.remember(shouldDeferReveal: true)
        XCTAssertTrue(retention.shouldDeferReveal)
        retention.invalidate()
        XCTAssertFalse(retention.shouldDeferReveal)
    }

    @MainActor
    func testBackdropSamplingDetectsBrightAndMixedBackdropsAcrossInterfaceStyles() {
        func sample(_ render: (CGContext) -> Void) -> UIImage {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: CGSize(width: 32, height: 8), format: format).image { ctx in
                render(ctx.cgContext)
            }
        }
        let pureBlackWithGlyph = sample { cg in
            UIColor.black.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 32, height: 8))
            UIColor.systemBlue.setFill()
            cg.fill(CGRect(x: 4, y: 1, width: 3, height: 5))
        }
        let darkCardWithGlyph = sample { cg in
            UIColor(white: 0.16, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 32, height: 8))
            UIColor.white.setFill()
            cg.fill(CGRect(x: 4, y: 2, width: 2, height: 4))
        }
        let pureWhiteWithGlyph = sample { cg in
            UIColor.white.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 32, height: 8))
            UIColor.systemBlue.setFill()
            cg.fill(CGRect(x: 4, y: 1, width: 3, height: 5))
        }
        let mixedGray = sample { cg in
            UIColor(white: 0.40, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 32, height: 8))
        }
        let splitBrightCard = sample { cg in
            UIColor(white: 0.10, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 32, height: 8))
            UIColor.white.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 12, height: 8))
        }
        let darkPhoto = sample { cg in
            UIColor(white: 0.20, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: 32, height: 8))
        }

        XCTAssertFalse(TabBarBackdropSampler.shouldDeferReveal(for: pureBlackWithGlyph, interfaceStyle: .dark))
        XCTAssertFalse(TabBarBackdropSampler.shouldDeferReveal(for: darkCardWithGlyph, interfaceStyle: .dark))
        XCTAssertTrue(TabBarBackdropSampler.shouldDeferReveal(for: pureWhiteWithGlyph, interfaceStyle: .dark))
        XCTAssertTrue(TabBarBackdropSampler.shouldDeferReveal(for: mixedGray, interfaceStyle: .dark))
        XCTAssertTrue(TabBarBackdropSampler.shouldDeferReveal(for: splitBrightCard, interfaceStyle: .dark))

        XCTAssertFalse(TabBarBackdropSampler.shouldDeferReveal(for: pureWhiteWithGlyph, interfaceStyle: .light))
        XCTAssertTrue(TabBarBackdropSampler.shouldDeferReveal(for: darkPhoto, interfaceStyle: .light))

        let region = TabBarBackdropSampler.sampleRegion(
            for: CGRect(x: 0, y: 791, width: 402, height: 83),
            in: CGRect(x: 0, y: 0, width: 402, height: 874),
            bottomSafeArea: 34
        )
        XCTAssertNotNil(region)
        if let region {
            XCTAssertGreaterThan(region.minX, 0)
            XCTAssertLessThan(region.maxX, 402)
            XCTAssertLessThan(region.maxY, 874 - 34)
        }
        XCTAssertNil(TabBarBackdropSampler.sampleRegion(
            for: CGRect(x: 0, y: 900, width: 402, height: 83),
            in: CGRect(x: 0, y: 0, width: 402, height: 874),
            bottomSafeArea: 34
        ))
    }

}
