import XCTest
import UIKit
@testable import TiebaArc

final class P36MediaTests: XCTestCase {
    @MainActor
    func testThumbnailDarkeningDefaultsOffAndKeepsExplicitChoice() throws {
        let suite = "com.tieba.arc.tests.p36.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let fresh = AppPreferences(defaults: defaults)
        XCTAssertFalse(fresh.imageDarkenWhenNightMode)
        fresh.imageDarkenWhenNightMode = true
        XCTAssertTrue(AppPreferences(defaults: defaults).imageDarkenWhenNightMode)
        fresh.imageDarkenWhenNightMode = false
        XCTAssertFalse(AppPreferences(defaults: defaults).imageDarkenWhenNightMode)
    }

    func testThumbnailMaskRequiresExplicitChoiceAndDarkAppearance() {
        XCTAssertEqual(PhotoHeroAppearance.thumbnailDarkeningOpacity(enabled: false, isDark: true), 0)
        XCTAssertEqual(PhotoHeroAppearance.thumbnailDarkeningOpacity(enabled: true, isDark: false), 0)
        XCTAssertEqual(PhotoHeroAppearance.thumbnailDarkeningOpacity(enabled: true, isDark: true), 0.35)
    }

    @MainActor
    func testHeroKeepsTheRegisteredSourceMaskWithLiveCoordinates() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let sourceView = UIView(frame: CGRect(x: 16, y: 180, width: 120, height: 120))
        window.addSubview(sourceView)
        let state = PhotoTransitionState()
        let id = PhotoSourceID(postID: 36, index: 0)
        let item = PicViewItem(id: "source", url: "https://example.com/source.jpg",
                               originUrl: "https://example.com/source.jpg")
        state.attach(sourceView, id: id, photoID: item.id, radius: 12, darkeningOpacity: 0.35)
        state.begin(at: id)
        let source = try XCTUnwrap(state.source(for: item, in: window, capture: false))
        XCTAssertEqual(source.darkeningOpacity, 0.35)
        sourceView.frame.origin.y = 320
        XCTAssertEqual(try XCTUnwrap(state.source(for: item, in: window, capture: false)).frame.minY, 320)
        state.detach(sourceView, id: id)
        state.end()
        XCTAssertNil(state.source(for: item, in: window, capture: false))
    }

    @MainActor
    func testHeroUsesUndarkenedLoadedPixelsAndPreservesThemAcrossMarkerUpdates() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let view = UIView(frame: CGRect(x: 16, y: 180, width: 120, height: 120))
        window.addSubview(view)
        let state = PhotoTransitionState()
        let id = PhotoSourceID(postID: 36, index: 1)
        let item = PicViewItem(id: "raw", url: "https://example.com/raw.jpg",
                               originUrl: "https://example.com/raw.jpg")
        state.attach(view, id: id, photoID: item.id, radius: 12, darkeningOpacity: 0.35)
        let image = UIImage()
        state.rememberSourceImage(image, id: id)
        state.attach(view, id: id, photoID: item.id, radius: 12, darkeningOpacity: 0.35)
        let source = try XCTUnwrap(state.source(for: item, in: window, capture: true))
        XCTAssertTrue(source.image === image)
        XCTAssertFalse(source.imageIncludesDarkening)
        XCTAssertEqual(source.darkeningOpacity, 0.35)
        state.detach(view, id: id)
        state.rememberSourceImage(image, id: id)
        state.attach(view, id: id, photoID: item.id, radius: 12)
        XCTAssertEqual(try XCTUnwrap(state.source(for: item, in: window, capture: false)).darkeningOpacity, 0)
    }
}
