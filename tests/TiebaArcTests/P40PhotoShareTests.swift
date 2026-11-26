import XCTest
import UIKit
@testable import TiebaArc

final class P40PhotoShareTests: XCTestCase {
    @MainActor
    func testLongPressAndAccessibleShareCoexistWithSingleAndDoubleTap() throws {
        let page = ZoomPhotoController(item: PicViewItem(id: "unavailable", url: "", originUrl: ""), index: 0)
        page.loadViewIfNeeded()
        let image = try XCTUnwrap(page.scrollView.subviews.first { $0.accessibilityIdentifier == "photo.image" })
        XCTAssertTrue(image.isUserInteractionEnabled)
        let longPress = try XCTUnwrap(image.gestureRecognizers?.compactMap { $0 as? UILongPressGestureRecognizer }.first)
        XCTAssertEqual(longPress.minimumPressDuration, 0.5)
        XCTAssertEqual(image.accessibilityCustomActions?.map(\.name), ["分享或保存图片"])
        let taps = page.scrollView.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer }
        XCTAssertEqual(Set(taps?.map(\.numberOfTapsRequired) ?? []), [1, 2])
    }

    @MainActor
    func testShareFilePreservesPNGBytesAndCleansUpAfterDismissal() async throws {
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }.pngData())
        let url = try await PhotoExport.shareURL(data: data)
        XCTAssertEqual(url.pathExtension, "png")
        XCTAssertEqual(try Data(contentsOf: url), data)
        PhotoExport.remove(url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
    }

    func testShareFileKeepsGIFTypeAndOriginalBytes() async throws {
        let data = try XCTUnwrap(Data(base64Encoded: "R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"))
        let url = try await PhotoExport.shareURL(data: data)
        defer { PhotoExport.remove(url) }
        XCTAssertEqual(url.pathExtension, "gif")
        XCTAssertEqual(try Data(contentsOf: url), data)
    }
}
