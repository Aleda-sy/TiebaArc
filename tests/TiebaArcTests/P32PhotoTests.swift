import XCTest
@testable import TiebaArc

final class P32PhotoTests: XCTestCase {
    private func image(_ id: String) -> PicViewItem {
        PicViewItem(id: id, url: "https://example.com/\(id).jpg", originUrl: "https://example.com/\(id).jpg")
    }

    func testEmptyGalleryCannotCreatePresentation() {
        XCTAssertNil(PhotoPresentation(items: [], index: 0))
        XCTAssertNil(PhotoGallerySnapshot(items: [], index: 99).selected)
    }

    func testPresentationCapturesItemsAndSelectionTogether() throws {
        let presentation = try XCTUnwrap(PhotoPresentation(items: [image("a"), image("b"), image("c")], index: 1))
        XCTAssertEqual(presentation.gallery.selected?.id, "b")
        XCTAssertEqual(presentation.gallery.index, 1)
    }

    func testIndexIsClampedAndInvalidURLsDoNotShiftSelectedImage() {
        XCTAssertEqual(PhotoGallerySnapshot(items: [image("a")], index: -1).selected?.id, "a")
        XCTAssertEqual(PhotoGallerySnapshot(items: [image("a"), image("b")], index: 99).selected?.id, "b")
        let invalid = PicViewItem(id: "invalid", url: "javascript:bad", originUrl: "")
        XCTAssertEqual(PhotoGallerySnapshot(items: [invalid, image("b")], index: 1).selected?.id, "b")
    }

    func testServerGalleryKeepsClickedAnchorRatherThanLastImage() {
        let local = PhotoGallerySnapshot(items: [image("a"), image("b"), image("c")], index: 1)
        let merged = local.merging(serverItems: [image("a"), image("b"), image("c"), image("d")])
        XCTAssertEqual(merged.selected?.id, "b")
        XCTAssertEqual(merged.items.map(\.id), ["a", "b", "c", "d"])
    }

    func testSparseServerGalleryKeepsAllFallbackImagesAndDeduplicates() {
        let local = PhotoGallerySnapshot(items: [image("a"), image("b"), image("c")], index: 1)
        let merged = local.merging(serverItems: [image("d"), image("d")])
        XCTAssertEqual(Set(merged.items.map(\.id)), ["a", "b", "c", "d"])
        XCTAssertEqual(merged.items.count, 4)
        XCTAssertEqual(merged.selected?.id, "b")
        XCTAssertEqual(local.merging(serverItems: []).items, local.items)
    }

    func testLongImageStartsFullyVisibleAndCanZoomToWindowWidth() {
        let layout = PhotoZoomLayout(image: CGSize(width: 1000, height: 10000), viewport: CGSize(width: 400, height: 800))
        XCTAssertEqual(layout.minimumScale, 0.08, accuracy: 0.001)
        XCTAssertEqual(layout.doubleTapScale, 0.4, accuracy: 0.001)
        XCTAssertGreaterThan(layout.maximumScale, layout.minimumScale)
        let invalid = PhotoZoomLayout(image: .zero, viewport: .zero)
        XCTAssertTrue(invalid.minimumScale.isFinite)
        XCTAssertGreaterThan(invalid.minimumScale, 0)
    }
}
