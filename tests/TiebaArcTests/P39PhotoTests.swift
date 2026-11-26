import XCTest
@testable import TiebaArc

final class P39PhotoTests: XCTestCase {
    func testOverviewFitsCompleteImageInPhoneAndTabletOrientations() {
        let viewports = [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402),
                         CGSize(width: 1024, height: 1366), CGSize(width: 1366, height: 1024)]
        let images = [CGSize(width: 1600, height: 1000), CGSize(width: 1000, height: 1600),
                      CGSize(width: 1000, height: 10000), CGSize(width: 10000, height: 1000)]
        for viewport in viewports {
            for image in images {
                let layout = PhotoZoomLayout(image: image, viewport: viewport)
                let width = image.width * layout.minimumScale
                let height = image.height * layout.minimumScale
                XCTAssertLessThanOrEqual(width, viewport.width + 0.001)
                XCTAssertLessThanOrEqual(height, viewport.height + 0.001)
                XCTAssertTrue(abs(width - viewport.width) < 0.001 || abs(height - viewport.height) < 0.001)
            }
        }
    }

    func testPortraitInLandscapeTabletDoubleTapFitsWidthForReading() {
        let layout = PhotoZoomLayout(image: CGSize(width: 1000, height: 1800),
                                     viewport: CGSize(width: 1366, height: 1024))
        XCTAssertEqual(layout.minimumScale, 1024.0 / 1800, accuracy: 0.0001)
        XCTAssertEqual(layout.doubleTapScale, 1.366, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(layout.doubleTapScale, layout.maximumScale)
    }

    func testVeryLongImageWidthFitRemainsReachableBeyondFiveTimesOverview() {
        let layout = PhotoZoomLayout(image: CGSize(width: 1000, height: 100000),
                                     viewport: CGSize(width: 1366, height: 1024))
        XCTAssertEqual(layout.minimumScale, 0.01024, accuracy: 0.00001)
        XCTAssertEqual(layout.doubleTapScale, 1.366, accuracy: 0.0001)
        XCTAssertGreaterThan(layout.doubleTapScale, layout.minimumScale * 5)
        XCTAssertGreaterThanOrEqual(layout.maximumScale, layout.doubleTapScale)
    }

    func testWideImageDoubleTapUsesUsefulMagnificationWithinLimits() {
        let layout = PhotoZoomLayout(image: CGSize(width: 1600, height: 1000),
                                     viewport: CGSize(width: 402, height: 874))
        XCTAssertEqual(layout.doubleTapScale, layout.minimumScale * 2.5, accuracy: 0.0001)
        XCTAssertLessThanOrEqual(layout.doubleTapScale, layout.maximumScale)
    }

    func testInvalidImageAndViewportHaveFinitePositiveZoomScales() {
        for image in [CGSize.zero, CGSize(width: CGFloat.infinity, height: 1), CGSize(width: 1, height: -1)] {
            let layout = PhotoZoomLayout(image: image, viewport: .zero)
            XCTAssertTrue(layout.minimumScale.isFinite && layout.minimumScale > 0)
            XCTAssertTrue(layout.doubleTapScale.isFinite && layout.doubleTapScale > 0)
            XCTAssertGreaterThanOrEqual(layout.maximumScale, layout.doubleTapScale)
        }
    }
}
