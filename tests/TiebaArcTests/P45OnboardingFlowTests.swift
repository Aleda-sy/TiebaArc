import SwiftUI
import XCTest
@testable import TiebaArc

final class P45OnboardingFlowTests: XCTestCase {
    func testAccountResetKeepsOnboardingPresented() {
        XCTAssertFalse(
            OnboardingFlowPolicy.shouldDismissPresentedDuringAccountReset(isOnboardingPresented: true)
        )
        XCTAssertTrue(
            OnboardingFlowPolicy.shouldDismissPresentedDuringAccountReset(isOnboardingPresented: false)
        )
    }

    func testLoginCompletionAdvancesOnboardingOnlyFromFirstStep() {
        XCTAssertTrue(
            OnboardingFlowPolicy.shouldAdvanceToPreferences(
                currentStep: 0,
                loginSheetPresented: false,
                isLoggedIn: true
            )
        )
        XCTAssertFalse(
            OnboardingFlowPolicy.shouldAdvanceToPreferences(
                currentStep: 0,
                loginSheetPresented: true,
                isLoggedIn: true
            )
        )
        XCTAssertFalse(
            OnboardingFlowPolicy.shouldAdvanceToPreferences(
                currentStep: 0,
                loginSheetPresented: false,
                isLoggedIn: false
            )
        )
        XCTAssertFalse(
            OnboardingFlowPolicy.shouldAdvanceToPreferences(
                currentStep: 1,
                loginSheetPresented: false,
                isLoggedIn: true
            )
        )
    }

    @MainActor
    func testStackResetCanPreservePresentedControllerWhilePoppingToRoot() async throws {
        let root = UIViewController()
        let navigation = TiebaNavigationController(rootViewController: root)
        navigation.loadViewIfNeeded()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        navigation.pushViewController(UIViewController(), animated: false)
        let modal = UIViewController()
        await present(modal, from: navigation)
        XCTAssertIdentical(navigation.presentedViewController, modal)

        TiebaTabController.resetStacks([navigation], dismissPresented: false)

        XCTAssertIdentical(navigation.presentedViewController, modal)
        XCTAssertIdentical(navigation.topViewController, root)
    }

    @MainActor
    private func present(_ modal: UIViewController, from presenter: UIViewController) async {
        await withCheckedContinuation { continuation in
            presenter.present(modal, animated: false) {
                continuation.resume()
            }
        }
    }
}
