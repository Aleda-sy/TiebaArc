import XCTest
import UIKit
@testable import TiebaLite

final class P34LinkPhotoTests: XCTestCase {
    func testPlainThreadNumberAndMixedShareText() {
        XCTAssertEqual(TiebaLinkParser.parse(" 123456\n"), .thread(123456))
        XCTAssertEqual(TiebaLinkParser.parse("分享一个帖子：https://tieba.baidu.com/p/876543?share=1。"), .thread(876543))
        XCTAssertEqual(TiebaLinkParser.parse("看这里 tieba.baidu.com/p/876543"), .thread(876543))
        XCTAssertEqual(TiebaLinkParser.parse("百度贴吧【新百合】 https://tieba.baidu.com/f?kw=%E6%96%B0%E7%99%BE%E5%90%88"), .forum("新百合"))
    }

    func testForumEncodingAndLegacyMobileLinks() {
        XCTAssertEqual(TiebaLinkParser.parse("https://tieba.baidu.com/f?kw=C%2B%2B"), .forum("C++"))
        XCTAssertEqual(TiebaLinkParser.parse("https://tieba.baidu.com/f?kw=hello+world"), .forum("hello world"))
        XCTAssertEqual(TiebaLinkParser.parse("https://wapp.baidu.com/mo/q/m?word=%E6%88%91%E7%9A%84%E4%B8%96%E7%95%8C"), .forum("我的世界"))
        XCTAssertEqual(TiebaLinkParser.parse("https://wapp.baidu.com/mo/q/m?kz=7654321&word=hello"), .thread(7654321))
    }

    func testColdAndWarmDeepLinkValuesAreTheSameRoutes() throws {
        XCTAssertEqual(TiebaLinkParser.parse("tblite://thread/123456"), .thread(123456))
        let result = try XCTUnwrap(TiebaLinkParser.parse("tblite://forum/%E6%96%B0%E7%99%BE%E5%90%88"))
        XCTAssertEqual(result, .forum("新百合"))
        XCTAssertEqual(result.route, .forum("新百合"))
    }

    func testRejectsInvalidNumbersSchemesAndLookalikeDomains() {
        for value in ["0", "-1", "１２３４５６", "9223372036854775808", "tblite://thread/12/34",
                      "https://tieba.baidu.com.evil.example/p/123", "https://evil.tieba.baidu.com/p/123",
                      "https://evil.example/tieba.baidu.com/p/123", "https://u@tieba.baidu.com/p/123",
                      "javascript://tieba.baidu.com/p/123", "https://tieba.baidu.com:8443/p/123",
                      "https://tieba.baidu.com/f?kw="] {
            XCTAssertNil(TiebaLinkParser.parse(value), value)
        }
    }

    func testFeedImageSelectionIsIndependentFromItsThreadRoute() throws {
        var thread = Tieba_ThreadInfo()
        thread.id = 1001
        thread.forumID = 9
        thread.forumName = "新百合"
        thread.title = "图文热区隔离"
        thread.media = (1...3).map { index in
            var media = Tieba_Media()
            media.srcPic = "https://example.com/preview-\(index).jpg"
            media.originPic = "https://example.com/original-\(index).jpg"
            return media
        }
        let context = FeedNavigationContext(currentForumName: "新百合")
        let photo = try XCTUnwrap(context.photoPresentation(for: thread, index: 1))
        XCTAssertEqual(photo.gallery.items.count, 3)
        XCTAssertEqual(photo.gallery.selected?.originUrl, "https://example.com/original-2.jpg")
        XCTAssertEqual(photo.context?.threadId, 1001)
        guard case .thread(let id, _, _, _, _, _) = context.threadRoute(for: thread) else { return XCTFail() }
        XCTAssertEqual(id, 1001)
        XCTAssertNil(context.forumRoute(for: thread))
    }

    func testInvalidMediaDoesNotShiftTheVisiblePhotoIndex() throws {
        var thread = Tieba_ThreadInfo()
        var valid = Tieba_Media()
        valid.srcPic = "https://example.com/valid.jpg"
        thread.media = [Tieba_Media(), valid]
        let context = FeedNavigationContext()
        let items = context.photoItems(for: thread)
        let photo = try XCTUnwrap(context.presentation(items: items, thread: thread, index: 0))
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(photo.gallery.selected?.url, "https://example.com/valid.jpg")
        XCTAssertNil(context.photoPresentation(for: Tieba_ThreadInfo(), index: 0))
    }

    func testHeroDragFollowsFingerWithoutDriftingToAnOffscreenSource() {
        let frame = CGRect(x: 0, y: 200, width: 390, height: 260)
        let dragged = PhotoHeroGeometry.draggedFrame(frame, translation: CGPoint(x: 28, y: 150), viewportHeight: 844)
        XCTAssertEqual(dragged.midX, frame.midX + 28, accuracy: 0.001)
        XCTAssertEqual(dragged.midY, frame.midY + 150, accuracy: 0.001)
        XCTAssertLessThan(dragged.width, frame.width)
        XCTAssertEqual(dragged.width / dragged.height, frame.width / frame.height, accuracy: 0.001)
    }

    func testHeroRejectsClippedAndInvalidSourceCoordinates() {
        let rect = CGRect(x: 0, y: 100, width: 200, height: 200)
        XCTAssertTrue(PhotoHeroGeometry.isUsableSource(rect, visible: rect))
        XCTAssertFalse(PhotoHeroGeometry.isUsableSource(rect, visible: CGRect(x: 0, y: 100, width: 200, height: 100)))
        XCTAssertFalse(PhotoHeroGeometry.isUsableSource(rect, visible: .null))
        XCTAssertFalse(PhotoHeroGeometry.isUsableSource(.zero, visible: .zero))
    }

    @MainActor
    func testHeroResolvesLiveWindowCoordinatesInsteadOfReusingOpeningRect() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let content = UIView(frame: window.bounds)
        window.addSubview(content)
        let source = UIView(frame: CGRect(x: 16, y: 200, width: 100, height: 100))
        content.addSubview(source)
        let state = PhotoTransitionState()
        let id = PhotoSourceID(postID: 42, index: 0)
        let item = PicViewItem(id: "live-source", url: "https://example.com/photo.jpg",
                               originUrl: "https://example.com/photo.jpg")
        state.attach(source, id: id, photoID: item.id, radius: 12)
        state.begin(at: id)
        XCTAssertEqual(try XCTUnwrap(state.source(for: item, in: window, capture: false)).frame, source.frame)
        source.frame.origin.y = 360
        XCTAssertEqual(try XCTUnwrap(state.source(for: item, in: window, capture: false)).frame.minY, 360)
        source.frame.origin.y = 900
        XCTAssertNil(state.source(for: item, in: window, capture: false))
        state.detach(source, id: id)
        state.end()
        XCTAssertNil(state.source(for: item, in: window, capture: false))
    }
}
