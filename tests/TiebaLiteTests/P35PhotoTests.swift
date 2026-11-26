import XCTest
import UIKit
@testable import TiebaLite

final class P35PhotoTests: XCTestCase {
    func testDismissAcceptsDownwardDiagonalsButLeavesHorizontalPagingAlone() {
        XCTAssertTrue(PhotoDismissGesturePolicy.isDownwardDismiss(CGPoint(x: 240, y: 200)))
        XCTAssertTrue(PhotoDismissGesturePolicy.isDownwardDismiss(CGPoint(x: -240, y: 200)))
        XCTAssertTrue(PhotoDismissGesturePolicy.isDownwardDismiss(CGPoint(x: 0, y: 200)))
        XCTAssertFalse(PhotoDismissGesturePolicy.isDownwardDismiss(CGPoint(x: 400, y: 100)))
        XCTAssertFalse(PhotoDismissGesturePolicy.isDownwardDismiss(CGPoint(x: -400, y: 100)))
        XCTAssertFalse(PhotoDismissGesturePolicy.isDownwardDismiss(CGPoint(x: 0, y: -200)))
        XCTAssertFalse(PhotoDismissGesturePolicy.isDownwardDismiss(.zero))
    }

    func testDismissZoomToleranceIsRelativeToMinimumScale() {
        XCTAssertTrue(PhotoDismissGesturePolicy.isAtMinimumZoom(scale: 1.005, minimum: 1, isZooming: false))
        XCTAssertFalse(PhotoDismissGesturePolicy.isAtMinimumZoom(scale: 1.02, minimum: 1, isZooming: false))
        XCTAssertTrue(PhotoDismissGesturePolicy.isAtMinimumZoom(scale: 0.01005, minimum: 0.01, isZooming: false))
        XCTAssertFalse(PhotoDismissGesturePolicy.isAtMinimumZoom(scale: 0.0105, minimum: 0.01, isZooming: false))
        XCTAssertFalse(PhotoDismissGesturePolicy.isAtMinimumZoom(scale: 1, minimum: 1, isZooming: true))
    }

    @MainActor
    func testUnzoomedLongImageCanDismissAwayFromItsTop() {
        let page = ZoomPhotoController(item: PicViewItem(id: "long", url: "https://example.com/long.jpg",
                                                        originUrl: "https://example.com/long.jpg"), index: 0)
        page.scrollView.bounds.size = CGSize(width: 400, height: 800)
        page.scrollView.contentSize = CGSize(width: 400, height: 2400)
        page.scrollView.contentOffset = CGPoint(x: 0, y: 1200)
        XCTAssertTrue(page.canDismiss)
    }
}
