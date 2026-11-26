import XCTest
import SwiftUI
@testable import TiebaArc

final class P40ThemeSafetyTests: XCTestCase {
    @MainActor
    func testSafetyDefaultsPersistAndResetWithoutChangingReadingPreferences() throws {
        let suite = "com.tieba.arc.tests.p40.safety.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertFalse(prefs.safeMode)
        XCTAssertFalse(prefs.skipReplyRiskWarning)

        prefs.safeMode = true
        prefs.skipReplyRiskWarning = true
        prefs.incognitoMode = true
        prefs.fontScale = 1.2
        let restored = AppPreferences(defaults: defaults)
        XCTAssertTrue(restored.safeMode)
        XCTAssertTrue(restored.skipReplyRiskWarning)

        restored.resetSafetySettings()
        let reset = AppPreferences(defaults: defaults)
        XCTAssertFalse(reset.safeMode)
        XCTAssertFalse(reset.skipReplyRiskWarning)
        XCTAssertTrue(reset.incognitoMode)
        XCTAssertEqual(reset.fontScale, 1.2)
    }

    @MainActor
    func testThreeAppearanceModesPersistAndOverrideLegacyMigration() throws {
        let suite = "com.tieba.arc.tests.p40.appearance.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(prefs.appearanceMode, .system)
        XCTAssertNil(prefs.preferredColorScheme)

        prefs.appearanceMode = .light
        defaults.set(false, forKey: "follow_system_night")
        let light = AppPreferences(defaults: defaults)
        XCTAssertEqual(light.appearanceMode, .light)
        XCTAssertEqual(light.preferredColorScheme, .light)

        light.appearanceMode = .dark
        XCTAssertEqual(AppPreferences(defaults: defaults).preferredColorScheme, .dark)
        light.appearanceMode = .system
        XCTAssertNil(AppPreferences(defaults: defaults).preferredColorScheme)
    }

    @MainActor
    func testLegacyManualAppearanceMigratesToDarkAndKeepsSavedSafetyChoice() throws {
        let suite = "com.tieba.arc.tests.p40.migration.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "follow_system_night")
        defaults.set(true, forKey: "safeMode")
        defaults.set("blue", forKey: "theme")
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(prefs.appearanceMode, .dark)
        XCTAssertEqual(defaults.string(forKey: "appearance_mode"), "dark")
        XCTAssertTrue(prefs.safeMode)
        XCTAssertEqual(prefs.theme, AppTheme.tieba.rawValue)
    }

    @MainActor
    func testPresetSelectionClearsCustomColorAndUpdatesBothAppearancesImmediately() throws {
        let suite = "com.tieba.arc.tests.p40.accent.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        prefs.customPrimaryColor = "#2367AB"
        prefs.selectAccentTheme(.red)
        XCTAssertEqual(prefs.customPrimaryColor, "")
        XCTAssertEqual(prefs.resolvedAccentHex(for: .light), "#B23C43")
        XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), "#B23C43")
        XCTAssertEqual(AppPreferences(defaults: defaults).theme, AppTheme.red.rawValue)

        prefs.customPrimaryColor = "#2367AB"
        XCTAssertEqual(prefs.resolvedAccentHex(for: .light), "#2367AB")
        XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), "#2367AB")
        prefs.selectAccentTheme(.tieba)
        XCTAssertEqual(AppPreferences(defaults: defaults).resolvedAccentHex(for: .light), "#3566BE")
    }

    @MainActor
    func testEveryPresetUsesItsActualColorAndKeepsWhiteButtonLabelsReadable() throws {
        let suite = "com.tieba.arc.tests.p40.palette.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(AppTheme.presets.count, 5)
        for preset in AppTheme.presets {
            prefs.selectAccentTheme(preset)
            XCTAssertEqual(prefs.resolvedAccentHex(for: .light), preset.primaryHex)
            XCTAssertEqual(prefs.resolvedAccentHex(for: .dark), preset.primaryHex)
            let rgb = try XCTUnwrap(UInt32(preset.primaryHex.dropFirst(), radix: 16))
            func linear(_ component: UInt32) -> Double {
                let value = Double(component) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            let luminance = 0.2126 * linear((rgb >> 16) & 0xFF)
                + 0.7152 * linear((rgb >> 8) & 0xFF) + 0.0722 * linear(rgb & 0xFF)
            XCTAssertGreaterThanOrEqual(1.05 / (luminance + 0.05), 4.5, preset.rawValue)
        }
    }
}
