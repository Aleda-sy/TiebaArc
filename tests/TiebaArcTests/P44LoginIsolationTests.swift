import SwiftUI
import WebKit
import XCTest
@testable import TiebaArc

final class P44LoginIsolationTests: XCTestCase {
    @MainActor
    func testLoginWebViewUsesFreshNonPersistentCookieStoreForEachPresentation() async throws {
        let first = try await makeLoginWebView()
        let second = try await makeLoginWebView()
        defer {
            first.window.isHidden = true
            second.window.isHidden = true
        }

        XCTAssertFalse(
            first.webView.configuration.websiteDataStore === WKWebsiteDataStore.default(),
            "登录 WebView 不得复用可能残留旧 Cookie 的默认持久会话"
        )
        XCTAssertFalse(
            first.webView.configuration.websiteDataStore === second.webView.configuration.websiteDataStore,
            "每次呈现登录页都应获得隔离的 Cookie Store"
        )
    }

    @MainActor
    private func makeLoginWebView() async throws -> LoginWebViewPresentation {
        let view = LoginWebView(url: URL(string: "about:blank")!) { _, _, _ in }
        let host = UIHostingController(rootView: view)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = host
        window.makeKeyAndVisible()

        for _ in 0..<20 {
            host.view.layoutIfNeeded()
            if let webView = firstWebView(in: host.view) {
                return LoginWebViewPresentation(window: window, host: host, webView: webView)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw NSError(domain: "P44LoginIsolationTests", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "LoginWebView did not create a WKWebView"])
    }

    @MainActor
    private func firstWebView(in view: UIView) -> WKWebView? {
        if let webView = view as? WKWebView {
            return webView
        }
        for subview in view.subviews {
            if let webView = firstWebView(in: subview) {
                return webView
            }
        }
        return nil
    }
}

@MainActor
private struct LoginWebViewPresentation {
    let window: UIWindow
    let host: UIHostingController<LoginWebView>
    let webView: WKWebView
}
