import SwiftUI
import XCTest
@testable import TiebaArc

@MainActor
final class P50BackgroundAndLayoutTests: XCTestCase {
    func testRegularColumnSettingsPresentationCoversPhoneDuoAndRegularLayouts() {
        let phone = RegularColumnSettingsPresentation.resolve(
            horizontalSizeClass: .compact,
            hasObservedRegularLayout: false
        )
        XCTAssertEqual(phone, .hidden)
        XCTAssertFalse(phone.showsOptions)

        let foldedDuo = RegularColumnSettingsPresentation.resolve(
            horizontalSizeClass: .compact,
            hasObservedRegularLayout: true
        )
        XCTAssertEqual(foldedDuo, .compactPreviouslyRegular)
        XCTAssertTrue(foldedDuo.showsOptions)
        XCTAssertEqual(foldedDuo.title(for: .landscape), "横屏列表栏数（展开时）")
        XCTAssertEqual(foldedDuo.title(for: .portrait), "竖屏列表栏数（展开时）")

        let expanded = RegularColumnSettingsPresentation.resolve(
            horizontalSizeClass: .regular,
            hasObservedRegularLayout: false
        )
        XCTAssertEqual(expanded, .regular)
        XCTAssertTrue(expanded.showsOptions)
        XCTAssertEqual(expanded.title(for: .landscape), "横屏列表栏数")
        XCTAssertEqual(expanded.title(for: .portrait), "竖屏列表栏数")
        XCTAssertEqual(
            RegularColumnSettingsPresentation.resolve(
                horizontalSizeClass: nil,
                hasObservedRegularLayout: true
            ),
            .hidden
        )
    }

    func testObservedRegularLayoutPreferencePersists() throws {
        let suite = "com.tieba.arc.tests.p50.observed-regular.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let initial = AppPreferences(defaults: defaults)
        XCTAssertFalse(initial.hasObservedRegularLayout)
        initial.hasObservedRegularLayout = true
        XCTAssertTrue(AppPreferences(defaults: defaults).hasObservedRegularLayout)
    }
}
