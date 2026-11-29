import XCTest
import SwiftUI
@testable import TiebaArc

final class P40ThemeSafetyTests: XCTestCase {
    @MainActor
    func testSafetyDefaultsPersistWithoutChangingReadingPreferences() throws {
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

        XCTAssertTrue(restored.incognitoMode)
        XCTAssertEqual(restored.fontScale, 1.2)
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
        XCTAssertEqual(AppPreferences(defaults: defaults).resolvedAccentHex(for: .light), "#4477E0")
        XCTAssertEqual(AppPreferences(defaults: defaults).resolvedAccentHex(for: .dark), "#64A1FF")
    }

    @MainActor
    func testEveryPresetResolvesReadableTextContrast() throws {
        let suite = "com.tieba.arc.tests.p40.palette.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(AppTheme.presets.count, 5)
        for preset in AppTheme.presets {
            prefs.selectAccentTheme(preset)
            let light = prefs.resolvedAccentHex(for: .light)
            let dark = prefs.resolvedAccentHex(for: .dark)
            XCTAssertEqual(light, preset == .tieba ? "#4477E0" : preset.primaryHex)
            XCTAssertEqual(dark, preset == .tieba ? "#64A1FF" : preset.primaryHex)
            let lightRGB = try XCTUnwrap(UInt32(light.dropFirst(), radix: 16))
            let darkRGB = try XCTUnwrap(UInt32(dark.dropFirst(), radix: 16))
            func linear(_ component: UInt32) -> Double {
                let value = Double(component) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            func luminance(_ rgb: UInt32) -> Double {
                0.2126 * linear((rgb >> 16) & 0xFF)
                    + 0.7152 * linear((rgb >> 8) & 0xFF) + 0.0722 * linear(rgb & 0xFF)
            }
            let whiteContrast = 1.05 / (luminance(lightRGB) + 0.05)
            let darkCardContrast = (luminance(darkRGB) + 0.05) / (0.01298 + 0.05)
            XCTAssertGreaterThanOrEqual(whiteContrast, 4.2, preset.rawValue)
            if preset == .tieba {
                XCTAssertGreaterThanOrEqual(darkCardContrast, 4.5, preset.rawValue)
            }
        }
    }
}
