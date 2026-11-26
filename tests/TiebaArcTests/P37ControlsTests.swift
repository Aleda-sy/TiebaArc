import XCTest
import SwiftUI
@testable import TiebaArc

final class P37ControlsTests: XCTestCase {
    @MainActor
    func testFreshIndependentPreferencesUseTiebaBlueInBothAppearances() throws {
        let suite = "com.tieba.arc.tests.p37.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(prefs.theme, "tieba")
        XCTAssertEqual(prefs.darkTheme, "grey_dark")
        XCTAssertEqual(prefs.resolvedAccentHex(for: .light), "#4477E0")
        XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), "#4477E0")
        XCTAssertTrue(prefs.safeMode)
    }

    @MainActor
    func testAppearanceSelectsItsOwnThemeAndKeepsAnExplicitReadableAccent() throws {
        let suite = "com.tieba.arc.tests.p37.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        prefs.theme = AppTheme.red.rawValue
        for darkTheme in [AppTheme.blueDark, .greyDark, .amoledDark] {
            prefs.darkTheme = darkTheme.rawValue
            XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), "#4477E0")
            XCTAssertEqual(prefs.resolvedAccentHex(for: .light), "#C51100")
        }
        prefs.customPrimaryColor = "#2359ab"
        XCTAssertEqual(prefs.resolvedAccentHex(for: .light), "#2359AB")
        XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), "#2359AB")
        XCTAssertEqual(AppPreferences(defaults: defaults).resolvedAccentHex(for: .dark), "#2359AB")
    }

    @MainActor
    func testUnreadableOrInvalidCustomAccentsCannotBecomeWhiteFilledControls() throws {
        let suite = "com.tieba.arc.tests.p37.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        for custom in ["#FFFFFF", "#FEFEFE", "not a color", "#FF", "#123456garbage"] {
            prefs.customPrimaryColor = custom
            XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), "#4477E0")
            XCTAssertEqual(prefs.resolvedAccentHex(for: .light), "#4477E0")
        }
        prefs.customPrimaryColor = "#000000"
        XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), "#4477E0")
        XCTAssertEqual(prefs.resolvedAccentHex(for: .light), "#000000")
        XCTAssertEqual(prefs.customPrimaryColor, "#000000", "Contrast fallback must not overwrite a saved choice")
    }

}
