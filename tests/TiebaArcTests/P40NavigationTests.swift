import XCTest
import SwiftUI
@testable import TiebaArc

final class P40NavigationTests: XCTestCase {
    @MainActor
    func testSwiftUITitleBridgeSurvivesNavigationLayout() throws {
        let host = TiebaHostingController(rootView: AnyView(
            Text("body")
                .navigationTitle("")
                .nativeLeadingTitle(forumDisplayName("minecraft"))
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("搜索") {} } }
        ))
        host.route = .forum("minecraft")
        let navigation = TiebaNavigationController(rootViewController: UIViewController())
        navigation.traitOverrides.horizontalSizeClass = .regular
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1024, height: 900)
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        navigation.pushViewController(host, animated: false)
        navigation.view.layoutIfNeeded()
        let item = try XCTUnwrap(host.navigationItem.leftBarButtonItems?.first)
        let titleView = try XCTUnwrap(item.customView as? NativeLeadingTitleView)
        XCTAssertEqual(titleView.titleLabel.text, "minecraft吧")
        XCTAssertGreaterThan(titleView.bounds.width, 0)
        XCTAssertGreaterThanOrEqual(titleView.bounds.height, 32)
        XCTAssertNotNil(titleView.window)
    }

    @MainActor
    func testRegularPageTitleUsesAnExplicitReadableLeadingView() throws {
        for title in ["5soul", "新百合", "minecraft"] {
            let host = TiebaHostingController(rootView: AnyView(Text("body")))
            host.route = .forum(title)
            host.title = title
            host.loadViewIfNeeded()
            host.view.frame = CGRect(x: 0, y: 0, width: 1024, height: 900)
            host.traitOverrides.horizontalSizeClass = .regular
            host.viewWillLayoutSubviews()
            let view = try XCTUnwrap(host.navigationItem.leftBarButtonItems?.first?.customView as? NativeLeadingTitleView)
            XCTAssertEqual(view.titleLabel.text, title)
            XCTAssertEqual(view.titleLabel.lineBreakMode, .byTruncatingTail)
            XCTAssertGreaterThanOrEqual(view.intrinsicContentSize.width, view.titleLabel.intrinsicContentSize.width)
            XCTAssertLessThanOrEqual(view.intrinsicContentSize.width, 260)
            XCTAssertGreaterThanOrEqual(view.bounds.height, 32)
            XCTAssertTrue(host.navigationItem.leftItemsSupplementBackButton)
            XCTAssertTrue(host.navigationItem.title?.isEmpty ?? true)
        }
    }

    @MainActor
    func testLeadingTitleReturnsToSystemTitleOnCompactWidth() {
        let host = TiebaHostingController(rootView: AnyView(Text("body")))
        host.route = .settings
        host.title = "设置"
        host.loadViewIfNeeded()
        host.traitOverrides.horizontalSizeClass = .regular
        host.viewWillLayoutSubviews()
        host.traitOverrides.horizontalSizeClass = .compact
        host.viewWillLayoutSubviews()
        XCTAssertEqual(host.navigationItem.title, "设置")
        XCTAssertNil(host.navigationItem.leftBarButtonItems)
        XCTAssertFalse(host.navigationItem.leftItemsSupplementBackButton)
    }
}
