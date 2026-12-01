import SwiftUI
import UIKit
import XCTest
@testable import TiebaArc

final class P59PolishTests: XCTestCase {
    @MainActor
    func testForcedHighRefreshDefaultsOffAndPersists() throws {
        let suite = "com.tieba.arc.tests.p59.refresh.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = AppPreferences(defaults: defaults)
        XCTAssertFalse(preferences.forceHighRefreshRate)

        preferences.forceHighRefreshRate = true
        XCTAssertTrue(AppPreferences(defaults: defaults).forceHighRefreshRate)
    }

    func testProMotionOptionOnlySupports120HzIPhones() {
        XCTAssertTrue(PromotionCapability.supports(idiom: .phone, maximumFramesPerSecond: 120))
        XCTAssertFalse(PromotionCapability.supports(idiom: .phone, maximumFramesPerSecond: 60))
        XCTAssertFalse(PromotionCapability.supports(idiom: .pad, maximumFramesPerSecond: 120))
    }

    func testHighRefreshDriverRunsOnlyWhenEnabledForegroundAndSupported() {
        XCTAssertTrue(HighRefreshRatePolicy.shouldRun(
            enabled: true, isForeground: true, isSupported: true
        ))
        XCTAssertFalse(HighRefreshRatePolicy.shouldRun(
            enabled: false, isForeground: true, isSupported: true
        ))
        XCTAssertFalse(HighRefreshRatePolicy.shouldRun(
            enabled: true, isForeground: false, isSupported: true
        ))
        XCTAssertFalse(HighRefreshRatePolicy.shouldRun(
            enabled: true, isForeground: true, isSupported: false
        ))
    }

    func testHighRefreshRangeRequestsFull120Hz() {
        let range = HighRefreshRatePolicy.frameRateRange
        XCTAssertEqual(range.minimum, 120)
        XCTAssertEqual(range.maximum, 120)
        XCTAssertEqual(range.preferred, 120)
    }

    @MainActor
    func testContinuousUpdateLinkIncludesRequiredPhaseAction() throws {
        guard #available(iOS 18.0, *) else {
            throw XCTSkip("UIUpdateLink requires iOS 18 or newer")
        }
        let scene = try XCTUnwrap(PromotionCapability.currentWindowScene)

        let link = HighRefreshRateUpdateLinkFactory.make(windowScene: scene)

        XCTAssertTrue(link.requiresContinuousUpdates)
        XCTAssertEqual(link.preferredFrameRateRange.minimum, 120)
        XCTAssertEqual(link.preferredFrameRateRange.maximum, 120)
        XCTAssertEqual(link.preferredFrameRateRange.preferred, 120)
        link.isEnabled = true
        XCTAssertTrue(link.isEnabled)
        link.isEnabled = false
        XCTAssertFalse(link.isEnabled)
    }

    func testThreadBodyUsesGlobalFontScaleWithoutExplicitOverride() {
        XCTAssertEqual(ThreadFontScaleResolver.resolve(override: nil, global: 0.85), 0.85)
        XCTAssertEqual(ThreadFontScaleResolver.resolve(override: 1.2, global: 0.85), 1.2)
    }

    func testConfirmedPhotoDismissKeepsControlsHiddenUntilExit() {
        XCTAssertTrue(PhotoDismissControlPolicy.controlsRemainHidden(
            after: .confirmed, currentlyHidden: true
        ))
    }

    func testCancelledPhotoDismissRestoresControls() {
        XCTAssertFalse(PhotoDismissControlPolicy.controlsRemainHidden(
            after: .cancelled, currentlyHidden: true
        ))
        XCTAssertFalse(PhotoDismissControlPolicy.controlsRemainHidden(
            after: .cancelled, currentlyHidden: false
        ))
    }
}
