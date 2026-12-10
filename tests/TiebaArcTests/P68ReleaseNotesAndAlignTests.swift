import XCTest
@testable import TiebaArc

final class P68ReleaseNotesAndAlignTests: XCTestCase {
    func testReleaseMarkdownParserSupportsReleaseNoteStructure() {
        let markdown = """
        # TiebaArc 1.1.8 Release Note

        本次更新说明

        ## 修复

        ### 楼层

        - 修复作者信息对齐
        - 更新日志支持 **Markdown**

        1. 第一步
        2. 第二步

        > 引用说明

        ---

        ```swift
        let version = "1.1.8"
        ```
        """

        XCTAssertEqual(ReleaseNoteMarkdownParser.parse(markdown), [
            .heading(level: 1, text: "TiebaArc 1.1.8 Release Note"),
            .paragraph("本次更新说明"),
            .heading(level: 2, text: "修复"),
            .heading(level: 3, text: "楼层"),
            .bullet("修复作者信息对齐"),
            .bullet("更新日志支持 **Markdown**"),
            .numbered(number: 1, text: "第一步"),
            .numbered(number: 2, text: "第二步"),
            .quote("引用说明"),
            .rule,
            .code("let version = \"1.1.8\"")
        ])
    }

    func testPlainReleaseNotesRemainReadableAsParagraphs() {
        XCTAssertEqual(ReleaseNoteMarkdownParser.parse("第一行\n\n第二行"),
                       [.paragraph("第一行"), .paragraph("第二行")])
    }
}
