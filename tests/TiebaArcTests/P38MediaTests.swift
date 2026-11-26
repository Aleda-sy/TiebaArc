import XCTest
import AVKit
@testable import TiebaArc

final class P38MediaTests: XCTestCase {
    func testThreadLevelVideoWorksWithoutAnInlineTypeFiveSegment() throws {
        var thread = Tieba_ThreadInfo()
        thread.id = 123
        thread.videoInfo.videoURL = "//tb-video.bdstatic.com/video/example.mp4"
        thread.videoInfo.thumbnailURL = "//imgsrc.baidu.com/video-cover.jpg"
        thread.videoInfo.videoDuration = 95
        thread.videoInfo.videoWidth = 1920
        thread.videoInfo.videoHeight = 1080
        let video = try XCTUnwrap(TiebaVideoDescriptor.thread(thread))
        XCTAssertTrue(thread.isVideo)
        XCTAssertEqual(video.videoURL?.absoluteString, "https://tb-video.bdstatic.com/video/example.mp4")
        XCTAssertEqual(video.webURL?.absoluteString, "https://tieba.baidu.com/p/123")
        XCTAssertEqual(video.durationText, "1:35")
        XCTAssertEqual(video.aspectRatio, 16.0 / 9, accuracy: 0.001)
        XCTAssertFalse(TiebaVideoDescriptor.hasInlineVideo(in: []))
    }

    func testInlineVideoUsesLinkForMediaSrcForPosterAndTextForWebFallback() throws {
        var content = Tieba_PbContent()
        content.type = 5
        content.link = "http://tb-video.bdstatic.com/example.mp4"
        content.src = "//imgsrc.baidu.com/cover.jpg"
        content.text = "https://tieba.baidu.com/p/456"
        content.bsize = "720,1280"
        content.duringTime = 13
        let video = try XCTUnwrap(TiebaVideoDescriptor.inline(content))
        XCTAssertEqual(video.videoURL?.scheme, "https")
        XCTAssertEqual(video.posterURL?.scheme, "https")
        XCTAssertEqual(video.webURL?.absoluteString, content.text)
        XCTAssertEqual(video.durationText, "0:13")
        XCTAssertEqual(video.width, 720)
        XCTAssertEqual(video.height, 1280)
        XCTAssertTrue(TiebaVideoDescriptor.hasInlineVideo(in: [content]))
    }

    func testFeedVideoFallsBackToInlineMetadataWhenTopicVideoURLIsMissing() throws {
        var content = Tieba_PbContent()
        content.type = 5
        content.link = "//tb-video.bdstatic.com/inline.mp4"
        content.duringTime = 30
        var thread = Tieba_ThreadInfo()
        thread.id = 234
        thread.richAbstract = [content]
        XCTAssertTrue(thread.isVideo)
        XCTAssertEqual(TiebaVideoDescriptor.thread(thread)?.videoURL?.lastPathComponent, "inline.mp4")
        thread.videoInfo.thumbnailURL = "//imgsrc.baidu.com/topic-poster.jpg"
        let video = try XCTUnwrap(TiebaVideoDescriptor.thread(thread))
        XCTAssertEqual(video.videoURL?.lastPathComponent, "inline.mp4")
        XCTAssertEqual(video.posterURL?.lastPathComponent, "topic-poster.jpg")
        XCTAssertEqual(video.durationText, "0:30")
    }

    func testLandingOnlyVideoKeepsAnInAppWebFallbackWithoutPretendingItIsMedia() throws {
        var content = Tieba_PbContent()
        content.type = 5
        content.text = "https://tieba.baidu.com/p/789"
        let video = try XCTUnwrap(TiebaVideoDescriptor.inline(content))
        XCTAssertNil(video.videoURL)
        XCTAssertNotNil(video.webURL)
        XCTAssertNil(TiebaVideoDescriptor.inline(Tieba_PbContent()))
        content.text = ""
        content.src = "https://imgsrc.baidu.com/cover-only.jpg"
        XCTAssertNil(TiebaVideoDescriptor.inline(content), "An inert inline poster must not suppress the thread-level video")
        content.link = "https://tieba.baidu.com/p/789"
        let linkedPage = try XCTUnwrap(TiebaVideoDescriptor.inline(content))
        XCTAssertNil(linkedPage.videoURL)
        XCTAssertEqual(linkedPage.webURL?.absoluteString, content.link)
    }

    func testVideoURLNormalizationRejectsUnsafeSchemesCredentialsAndMissingHosts() {
        for raw in ["", "javascript:alert(1)", "data:video/mp4;base64,AA", "https:///", "https://name:secret@example.com/a.mp4"] {
            XCTAssertNil(TiebaVideoRequest.webURL(raw), raw)
        }
        XCTAssertEqual(TiebaVideoRequest.webURL("  //tb-video.bdstatic.com/a.mp4?token=a%2Bb  ")?.absoluteString,
                       "https://tb-video.bdstatic.com/a.mp4?token=a%2Bb")
        XCTAssertEqual(TiebaVideoRequest.webURL("http://tb-video.bdstatic.com/a.mp4")?.scheme, "https")
        XCTAssertEqual(TiebaVideoRequest.webURL("https://cdn.example.com/a.m3u8")?.pathExtension, "m3u8")
    }

    func testInlineLandingPageKeepsThePlayableThreadVideoWithoutADuplicateCard() throws {
        let topic = TiebaVideoDescriptor(videoURL: URL(string: "https://tb-video.bdstatic.com/topic.mp4"),
                                        posterURL: URL(string: "https://imgsrc.baidu.com/topic.jpg"),
                                        duration: 75, width: 1280, height: 720)
        var content = Tieba_PbContent()
        content.type = 5
        content.text = "https://tieba.baidu.com/p/123"
        let merged = try XCTUnwrap(TiebaVideoDescriptor.inline(content, fallback: topic))
        XCTAssertEqual(merged.videoURL, topic.videoURL)
        XCTAssertEqual(merged.posterURL, topic.posterURL)
        XCTAssertEqual(merged.duration, 75)
        XCTAssertTrue(TiebaVideoDescriptor.hasInlineVideo(in: [content], fallback: topic))
        XCTAssertFalse(TiebaVideoDescriptor.hasInlineVideo(in: [], fallback: topic))
        XCTAssertNil(TiebaVideoDescriptor.inline(Tieba_PbContent(), fallback: topic))
    }

    func testMediaRequestHasTheSharedUserAgentAndNoCredentialsOrUnprovenReferer() throws {
        let url = try XCTUnwrap(TiebaVideoRequest.mediaURL("//tb-video.bdstatic.com/a.mp4"))
        let request = TiebaVideoRequest.request(for: url)
        XCTAssertEqual(request.url, url)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertEqual(request.value(forHTTPHeaderField: "User-Agent"), TiebaVideoRequest.userAgent)
        XCTAssertTrue(TiebaVideoRequest.userAgent.contains("tieba/12.52.1.0"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Referer"))
    }

    func testVideoDurationAndAspectHaveBoundedFallbacks() {
        XCTAssertNil(TiebaVideoDescriptor().durationText)
        XCTAssertEqual(TiebaVideoDescriptor(duration: 3661).durationText, "1:01:01")
        XCTAssertEqual(TiebaVideoDescriptor(width: 10000, height: 1).aspectRatio, 2)
        XCTAssertEqual(TiebaVideoDescriptor(width: 1, height: 10000).aspectRatio, 0.65)
        XCTAssertEqual(TiebaVideoDescriptor().aspectRatio, 16.0 / 9, accuracy: 0.001)
    }

    func testThreadPreviewCarriesListAgreementBeforeTheThreadRequestCompletes() throws {
        var thread = Tieba_ThreadInfo()
        thread.id = 123
        thread.agreeNum = 931
        thread.agree.agreeNum = 800
        thread.agree.hasAgree_p = 1
        let route = FeedNavigationContext().threadRoute(for: thread)
        guard case .thread(_, _, _, _, _, let preview) = route else { return XCTFail("Expected thread route") }
        let value = try XCTUnwrap(preview)
        XCTAssertEqual(value.agreeNum, 931)
        XCTAssertTrue(value.hasAgreed)
        XCTAssertEqual(value.initialAgreement.agreeNum, 931)
        XCTAssertEqual(value.initialAgreement.hasAgree_p, 1)
    }

    func testThreadPreviewUsesNestedCountFallbackAndClampsInvalidNegativeCounts() throws {
        var thread = Tieba_ThreadInfo()
        thread.id = 456
        thread.agree.agreeNum = 27
        guard case .thread(_, _, _, _, _, let preview) = FeedNavigationContext().threadRoute(for: thread) else {
            return XCTFail("Expected thread route")
        }
        XCTAssertEqual(preview?.agreeNum, 27)
        XCTAssertEqual(ThreadPreview(agreeNum: -1).initialAgreement.agreeNum, 0)
        XCTAssertFalse(ThreadPreview().hasAgreed)
    }

    @MainActor
    func testClosingNativePlaybackReleasesThePlayerItemAndIsIdempotent() throws {
        XCTAssertNil(Bundle.main.url(forResource: "P38Video", withExtension: "mp4"))
        let video = TiebaVideoDescriptor(videoURL: try XCTUnwrap(Bundle(for: Self.self).url(forResource: "P38Video", withExtension: "mp4")))
        let session = NativeVideoPlaybackSession(video: video)
        let player = try XCTUnwrap(session.player)
        XCTAssertNotNil(player.currentItem)
        session.stop()
        XCTAssertNil(player.currentItem)
        XCTAssertEqual(player.rate, 0)
        XCTAssertNil(session.player)
        session.stop()
        XCTAssertNil(session.player)
    }
}
