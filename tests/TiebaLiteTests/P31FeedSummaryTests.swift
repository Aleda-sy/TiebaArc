import XCTest
@testable import TiebaLite

final class P31FeedSummaryTests: XCTestCase {
    func testVisibleCoverRemovesTrailingAndRepeatedImagePlaceholders() {
        XCTAssertEqual(TiebaTextParser.feedSummary("这是摘要 [图片][图片]", showingMedia: true), "这是摘要")
        XCTAssertEqual(TiebaTextParser.feedSummary("[图片]", showingMedia: true), "")
    }

    func testInlinePlaceholderDoesNotJoinNeighboringWords() {
        XCTAssertEqual(TiebaTextParser.feedSummary("前文[图片]后文", showingMedia: true), "前文 后文")
        XCTAssertEqual(TiebaTextParser.feedSummary("photo[图片]caption", showingMedia: true), "photo caption")
    }

    func testNoCoverPreservesAttachmentInformation() {
        XCTAssertEqual(TiebaTextParser.feedSummary("[图片] 摘要 [图片]", showingMedia: false), "[图片] 摘要 [图片]")
        XCTAssertEqual(TiebaTextParser.feedSummary("<img src='old.jpg'>", showingMedia: false), "[图片]")
    }

    func testHTMLImagePlaceholderIsRemovedAfterNormalization() {
        XCTAssertEqual(TiebaTextParser.feedSummary("摘要<br><img src='old.jpg'>", showingMedia: true), "摘要")
        XCTAssertEqual(TiebaTextParser.feedSummary("摘要 &amp; 内容&nbsp;[图片]", showingMedia: true), "摘要 & 内容")
    }

    func testEmoticonsAndOtherAttachmentsAreNotRemoved() {
        let result = TiebaTextParser.feedSummary("😀#(滑稽) [图片] [视频][语音] image_emoticon33", showingMedia: true)
        XCTAssertEqual(result, "😀#(滑稽) [视频][语音] image_emoticon33")
        XCTAssertEqual(TiebaTextParser.segments(result), [
            .text("😀"), .emoticon(name: "滑稽", id: nil), .text(" [视频][语音] "),
            .emoticon(name: "表情", id: "image_emoticon33")
        ])
    }
}
