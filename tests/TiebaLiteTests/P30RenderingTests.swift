import XCTest
@testable import TiebaLite

final class P30RenderingTests: XCTestCase {
    @MainActor
    func testBundledEmoticonsRenderWithoutNetworkOrDiskCache() {
        let manager = EmoticonManager.shared
        for id in ["image_emoticon1", "image_emoticon28", "image_emoticon33"] {
            XCTAssertTrue(manager.displayURL(id).isFileURL)
            XCTAssertTrue(manager.displayURL(id).path.contains("Emoticons.bundle"))
            XCTAssertNotNil(manager.image(id: id, pointSize: 17))
        }
    }

    func testHTMLBreaksTagsAndEntitiesAreReadable() {
        XCTAssertEqual(TiebaTextParser.normalized("<p>第一行<br>第二行&nbsp;&amp; &#x1F600;</p>"),
                       "第一行\n第二行 & 😀")
        XCTAssertEqual(TiebaTextParser.normalized("&lt;div&gt;你好&lt;br/&gt;世界&lt;/div&gt;"), "你好\n世界")
        XCTAssertEqual(TiebaTextParser.normalized("&amp;lt;br&amp;gt;文字"), "文字")
    }

    func testTruncatedImageDoesNotLeakAttributes() {
        let raw = "我的摘要<br><img class=\"BDE_Smiley\" width=\"30\" heig"
        XCTAssertEqual(TiebaTextParser.normalized(raw), "我的摘要\n[表情]")
        XCTAssertFalse(TiebaTextParser.normalized(raw).contains("heig"))
    }

    func testHTMLSmileyKeepsItsProtocolImageID() {
        let html = "你好<img class='BDE_Smiley' src='https://static.tieba.baidu.com/tb/editor/images/client/image_emoticon33.png'>"
        XCTAssertEqual(TiebaTextParser.segments(html), [.text("你好"), .emoticon(name: "表情", id: "image_emoticon33")])
    }

    func testNamedHTMLEmoticonAndUnknownMediaFallback() {
        XCTAssertEqual(TiebaTextParser.segments("<img class=\"BDE_Smiley\" alt=\"小乖\"/>"),
                       [.emoticon(name: "小乖", id: nil)])
        XCTAssertEqual(TiebaTextParser.normalized("<img src='photo.jpg'>"), "[图片]")
    }

    func testBothEmoticonFormatsAndEmojiOffsets() {
        XCTAssertEqual(TiebaTextParser.segments("😀#(小乖)image_emoticon33结束"),
                       [.text("😀"), .emoticon(name: "小乖", id: nil),
                        .emoticon(name: "表情", id: "image_emoticon33"), .text("结束")])
        XCTAssertEqual(TiebaTextParser.segments("image_emoticon"), [.emoticon(name: "表情", id: "image_emoticon1")])
    }

    func testUnknownNamedEmoticonRemainsAReadableSegment() {
        XCTAssertEqual(TiebaTextParser.segments("A#(新的表情)B"),
                       [.text("A"), .emoticon(name: "新的表情", id: nil), .text("B")])
    }

    func testMathAndOrdinaryTextAreNotTreatedAsMarkup() {
        XCTAssertEqual(TiebaTextParser.normalized("1 < 2 && 3 > 2"), "1 < 2 && 3 > 2")
        XCTAssertEqual(TiebaTextParser.normalized("换行\n\n\n结束"), "换行\n\n结束")
        XCTAssertEqual(TiebaTextParser.normalized("<script>secret()</script><style>x{}</style>正文"), "正文")
        XCTAssertEqual(TiebaTextParser.normalized("<span title='1 > 0'>正文</span>"), "正文")
        XCTAssertEqual(TiebaTextParser.normalized("std::vector<int> 保存数据"), "std::vector<int> 保存数据")
        XCTAssertEqual(TiebaTextParser.normalized("a<b 时选择 b"), "a<b 时选择 b")
        XCTAssertEqual(TiebaTextParser.normalized("<b比较>保留</b比较>"), "<b比较>保留</b比较>")
    }

    func testProtobufPlainTextKeepsLiteralMarkupAndParsesEmoticons() {
        let raw = "<b>原文</b> &lt;int&gt; #(滑稽)image_emoticon33"
        XCTAssertEqual(TiebaTextParser.segments(raw, parseHTML: false), [
            .text("<b>原文</b> &lt;int&gt; "), .emoticon(name: "滑稽", id: nil),
            .emoticon(name: "表情", id: "image_emoticon33")
        ])
    }

    func testPreviewRegistersServerProvidedEmoticonAlias() {
        let name = "P30预览别名\(UUID().uuidString)"
        var emoticon = Tieba_PbContent()
        emoticon.type = 2
        emoticon.text = "image_emoticon33"
        emoticon.c = name
        XCTAssertNil(EmoticonManager.shared.idByName(name))
        XCTAssertEqual([emoticon].previewText, "#(image_emoticon33)")
        XCTAssertEqual(EmoticonManager.shared.idByName(name), "image_emoticon33")
    }

    func testProtobufEmoticonWithMissingNameIsPreserved() {
        var text = Tieba_PbContent()
        text.type = 0
        text.text = "这条回复"
        var emoticon = Tieba_PbContent()
        emoticon.type = 2
        emoticon.text = "image_emoticon33"
        XCTAssertEqual(TiebaTextParser.segments([text, emoticon].previewText),
                       [.text("这条回复"), .emoticon(name: "表情", id: "image_emoticon33")])
        XCTAssertEqual(TiebaTextParser.emoticonToken(id: "", name: ""), "[表情]")
    }

    func testNestedRepliesResolveNamesFromTopLevelUserList() {
        var user = Tieba_User()
        user.id = 42
        user.nameShow = "评论者昵称"
        user.portrait = "portrait"
        var sub = Tieba_SubPostList()
        sub.authorID = 42
        var post = Tieba_Post()
        post.subPostList.subPostList = [sub]
        var posts = [post]
        posts.resolveAuthors(AuthorResolver.map([user]))
        let resolved = posts[0].subPostList.subPostList[0]
        XCTAssertEqual(resolved.author.nameShow, "评论者昵称")
        XCTAssertEqual(resolved.displayAuthorName, "评论者昵称")
        XCTAssertNotNil(resolved.authorAvatarURL)
    }

    func testSparseInlineAuthorGetsMissingNamesWithoutLosingFields() {
        var known = Tieba_User()
        known.id = 7
        known.nameShow = "完整昵称"
        known.portrait = "server"
        var sub = Tieba_SubPostList()
        sub.authorID = 7
        sub.author.id = 7
        sub.author.portrait = "inline"
        sub.resolveAuthor(AuthorResolver.map([known]))
        XCTAssertEqual(sub.displayAuthorName, "完整昵称")
        XCTAssertEqual(sub.author.portrait, "inline")
    }

    func testSparseThreadAuthorDoesNotEraseUserListMetadata() {
        var known = Tieba_User()
        known.id = 7
        known.nameShow = "完整昵称"
        known.portrait = "portrait"
        var threadAuthor = Tieba_User()
        threadAuthor.id = 7
        let users = AuthorResolver.map([known, threadAuthor])
        XCTAssertEqual(users[7]?.nameShow, "完整昵称")
        XCTAssertEqual(users[7]?.portrait, "portrait")
    }

    func testReplyWithoutUserMetadataNeverDisplaysOnlyAColon() {
        var sub = Tieba_SubPostList()
        sub.authorID = 99
        XCTAssertEqual(sub.displayAuthorName, "用户 99")
        sub.authorID = 0
        XCTAssertEqual(sub.displayAuthorName, "贴吧用户")
        sub.author.name = "实际用户名"
        XCTAssertEqual(sub.displayAuthorName, "实际用户名")
    }
}
