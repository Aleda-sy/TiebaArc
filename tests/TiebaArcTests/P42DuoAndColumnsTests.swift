import XCTest
import SwiftUI
@testable import TiebaArc

final class P42DuoAndColumnsTests: XCTestCase {
    @MainActor
    func testBackdropSamplerSkipsVerticalSideBarsAndTopBars() {
        let windowBounds = CGRect(x: 0, y: 0, width: 840, height: 760)
        // Standard compact bottom pill / bar
        let compactBottom = CGRect(x: 0, y: 791, width: 402, height: 83)
        let compactWindow = CGRect(x: 0, y: 0, width: 402, height: 874)
        XCTAssertTrue(TabBarBackdropSampler.isBottomHorizontalBar(barFrame: compactBottom, in: compactWindow))
        XCTAssertFalse(TabBarBackdropSampler.isVerticalSideBar(bounds: CGRect(x: 0, y: 0, width: 402, height: 83)))
        XCTAssertNotNil(TabBarBackdropSampler.sampleRegion(for: compactBottom, in: compactWindow, bottomSafeArea: 34))

        // Side vertical rail (iOS 27.1 Duo / vertical side bar)
        let verticalRail = CGRect(x: 0, y: 0, width: 88, height: 760)
        XCTAssertTrue(TabBarBackdropSampler.isVerticalSideBar(bounds: verticalRail.size.width > 0 ? CGRect(origin: .zero, size: verticalRail.size) : .zero))
        XCTAssertFalse(TabBarBackdropSampler.isBottomHorizontalBar(barFrame: verticalRail, in: windowBounds))
        XCTAssertNil(TabBarBackdropSampler.sampleRegion(for: verticalRail, in: windowBounds, bottomSafeArea: 0))

        // Top floating tab bar (iPadOS 18+/26)
        let topBar = CGRect(x: 200, y: 24, width: 420, height: 52)
        XCTAssertFalse(TabBarBackdropSampler.isBottomHorizontalBar(barFrame: topBar, in: windowBounds))
        XCTAssertNil(TabBarBackdropSampler.sampleRegion(for: topBar, in: windowBounds, bottomSafeArea: 0))

        // Offscreen or zero bounds
        XCTAssertFalse(TabBarBackdropSampler.isBottomHorizontalBar(barFrame: .zero, in: compactWindow))
        XCTAssertFalse(TabBarBackdropSampler.isVerticalSideBar(bounds: .zero))
    }

    func testWideLayoutOrientationResolvesLiveWindowDimensions() {
        XCTAssertEqual(WideLayoutOrientation.resolve(windowSize: CGSize(width: 840, height: 760)), .landscape)
        XCTAssertEqual(WideLayoutOrientation.resolve(windowSize: CGSize(width: 1366, height: 1024)), .landscape)
        XCTAssertEqual(WideLayoutOrientation.resolve(windowSize: CGSize(width: 760, height: 840)), .portrait)
        XCTAssertEqual(WideLayoutOrientation.resolve(windowSize: CGSize(width: 683, height: 1024)), .portrait)
        XCTAssertEqual(WideLayoutOrientation.resolve(windowSize: CGSize(width: 800, height: 800)), .portrait)
        XCTAssertEqual(WideLayoutOrientation.resolve(windowSize: .zero), .portrait)
        XCTAssertEqual(WideLayoutOrientation.resolve(windowSize: CGSize(width: CGFloat.nan, height: 800)), .portrait)
    }

    @MainActor
    func testRegularLandscapeAndPortraitColumnsPersistIndependentlyAndClamp() {
        let suiteName = "com.tieba.arc.tests.p42.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initial = AppPreferences(defaults: defaults)
        XCTAssertEqual(initial.regularLandscapeColumns, 3)
        XCTAssertEqual(initial.regularPortraitColumns, 1)

        initial.setRegularColumns(2, for: .landscape)
        XCTAssertEqual(initial.regularLandscapeColumns, 2)
        XCTAssertEqual(initial.regularPortraitColumns, 1)

        initial.setRegularColumns(3, for: .portrait)
        XCTAssertEqual(initial.regularPortraitColumns, 3)
        XCTAssertEqual(initial.regularLandscapeColumns, 2)

        initial.regularLandscapeColumns = 9
        initial.regularPortraitColumns = 0
        XCTAssertEqual(initial.regularLandscapeColumns, 3)
        XCTAssertEqual(initial.regularPortraitColumns, 1)

        let reloaded = AppPreferences(defaults: defaults)
        XCTAssertEqual(reloaded.regularLandscapeColumns, 3)
        XCTAssertEqual(reloaded.regularPortraitColumns, 1)
    }

    func testResolvedColumnCountCoversCompactOuterScreenUnfoldedDuoAndSplitView() {
        // Normal iPhone compact & iPhone Duo folded outer compact screen -> always 1
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: .compact,
                windowSize: CGSize(width: 402, height: 874),
                landscapeColumns: 3, portraitColumns: 2),
            1)
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: .compact,
                windowSize: CGSize(width: 520, height: 480),
                landscapeColumns: 3, portraitColumns: 2),
            1)
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: nil,
                windowSize: CGSize(width: 840, height: 760),
                landscapeColumns: 3, portraitColumns: 2),
            1)

        // iPhone Duo unfolded portrait (regular, width <= height) -> defaults to 1, respects custom 2
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: .regular,
                windowSize: CGSize(width: 760, height: 840),
                landscapeColumns: 3, portraitColumns: 1),
            1)
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: .regular,
                windowSize: CGSize(width: 760, height: 840),
                landscapeColumns: 3, portraitColumns: 2),
            2)

        // iPhone Duo unfolded landscape (regular, width > height) -> defaults to 3, respects custom 1..3
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: .regular,
                windowSize: CGSize(width: 840, height: 760),
                landscapeColumns: 3, portraitColumns: 1),
            3)

        // iPad Split View half-screen & full-screen landscape/portrait
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: .regular,
                windowSize: CGSize(width: 683, height: 1024),
                landscapeColumns: 3, portraitColumns: 2),
            2)
        XCTAssertEqual(
            FeedGridMetrics.resolvedColumnCount(
                horizontalSizeClass: .regular,
                windowSize: CGSize(width: 1366, height: 1024),
                landscapeColumns: 2, portraitColumns: 1),
            2)
    }

    func testWaterfallPlanSupportsOneTwoAndThreeColumnsForDuoWidths() {
        let single = FeedWaterfallPlan(width: 728, columns: 1, spacing: 12, heights: [180, 220, 140])
        XCTAssertEqual(single.columnWidth, 728)
        XCTAssertEqual(single.frames.map(\.minX), [0, 0, 0])
        XCTAssertEqual(single.frames.map(\.minY), [0, 192, 424])

        let duoTwo = FeedWaterfallPlan(width: 808, columns: 2, spacing: 12, heights: [200, 150, 100])
        XCTAssertEqual(duoTwo.columnWidth, 398)
        XCTAssertEqual(duoTwo.frames[2].minX, 410)
        XCTAssertEqual(duoTwo.frames[2].minY, 162)

        let duoThree = FeedWaterfallPlan(width: 808, columns: 3, spacing: 12, heights: [120, 120, 120, 100])
        XCTAssertEqual(duoThree.frames.count, 4)
        XCTAssertEqual(duoThree.frames[3].minY, 132)
    }
}
