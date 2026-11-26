import XCTest
@testable import TiebaLite

final class P32RenderTests: XCTestCase {
    func testCardThreadRouteUsesThreadBusinessIDAndMetadata() {
        var thread = Tieba_ThreadInfo()
        thread.id = 321
        thread.threadID = 999
        thread.title = "帖子标题"
        thread.forumID = 654
        let context = FeedNavigationContext(currentForumName: "当前吧")

        XCTAssertEqual(context.threadRoute(for: thread),
                       .thread(id: 321, title: "帖子标题", forumId: 654,
                               preview: ThreadPreview(authorName: "贴吧用户", forumName: "当前吧")))
        thread.id = 0
        XCTAssertEqual(context.threadRoute(for: thread),
                       .thread(id: 999, title: "帖子标题", forumId: 654,
                               preview: ThreadPreview(authorName: "贴吧用户", forumName: "当前吧")))
    }

    func testForumContextSuppressesAllCardForumNavigation() {
        var thread = Tieba_ThreadInfo()
        thread.forumName = "目标吧"
        XCTAssertEqual(FeedNavigationContext().forumRoute(for: thread), .forum("目标吧"))
        XCTAssertNil(FeedNavigationContext(currentForumName: "目标吧").forumRoute(for: thread))
        XCTAssertNil(FeedNavigationContext(currentForumName: "其他吧").forumRoute(for: thread))
        thread.forumName = ""
        XCTAssertNil(FeedNavigationContext().forumRoute(for: thread))
    }

    @MainActor
    func testForumBlockPersistsAndRemovalPreservesOtherBlockTypes() throws {
        let suite = "TiebaLite.P32RenderTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let blocks = BlockManager(defaults: defaults)
        XCTAssertTrue(blocks.add(category: BlockManager.categoryBlackList, keywords: ["关键词"], isRegex: false))
        XCTAssertTrue(blocks.addUser(category: BlockManager.categoryBlackList, username: "用户", uid: "42"))
        XCTAssertTrue(blocks.addForum(name: " 论坛 "))

        let reloaded = BlockManager(defaults: defaults)
        XCTAssertTrue(reloaded.shouldBlock(forumName: "论坛"))
        XCTAssertFalse(reloaded.addForum(name: "论坛"))
        let forumBlock = try XCTUnwrap(reloaded.blackList.first { $0.type == BlockManager.typeForum })
        reloaded.remove(id: forumBlock.id)

        let afterRemoval = BlockManager(defaults: defaults)
        XCTAssertFalse(afterRemoval.shouldBlock(forumName: "论坛"))
        XCTAssertTrue(afterRemoval.shouldBlock(content: "包含关键词"))
        XCTAssertTrue(afterRemoval.shouldBlock(userId: 42, userName: "用户"))
    }

    @MainActor
    func testForumBlocksDoNotBecomeUserOrCommentKeywordBlocks() throws {
        let suite = "TiebaLite.P32RenderTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let blocks = BlockManager(defaults: defaults)
        XCTAssertTrue(blocks.addForum(name: "同名内容"))

        XCTAssertTrue(blocks.shouldBlock(forumName: " 同名内容 "))
        XCTAssertFalse(blocks.shouldBlock(forumName: "同名内容的其他吧"))
        XCTAssertFalse(blocks.shouldBlock(userId: 0, userName: "同名内容"))
        XCTAssertFalse(blocks.shouldBlock(content: "评论提到了同名内容"))
        XCTAssertTrue(blocks.addUser(category: BlockManager.categoryBlackList, username: "仅限用户", uid: "99"))
        XCTAssertTrue(blocks.add(category: BlockManager.categoryBlackList, keywords: ["仅限关键词"], isRegex: false))
        XCTAssertFalse(blocks.shouldBlock(forumName: "仅限用户"))
        XCTAssertFalse(blocks.shouldBlock(forumName: "仅限关键词"))
    }

    func testRenderCacheEvictsLeastRecentlyReadEntryAtCountLimit() {
        let cache = BoundedRenderCache<String, String>(maximumCount: 2, maximumCost: 100)
        cache.insert("first", for: "a", cost: 1)
        cache.insert("second", for: "b", cost: 1)
        XCTAssertEqual(cache.value(for: "a"), "first")
        cache.insert("third", for: "c", cost: 1)

        XCTAssertNil(cache.value(for: "b"))
        XCTAssertEqual(cache.value(for: "a"), "first")
        XCTAssertEqual(cache.value(for: "c"), "third")
        XCTAssertEqual(cache.count, 2)
    }

    func testRenderCacheHonorsMemoryBudgetAndSkipsOversizedEntries() {
        let cache = BoundedRenderCache<String, String>(maximumCount: 10, maximumCost: 5)
        cache.insert("first", for: "a", cost: 3)
        cache.insert("second", for: "b", cost: 3)
        XCTAssertNil(cache.value(for: "a"))
        XCTAssertEqual(cache.value(for: "b"), "second")
        cache.insert("oversized", for: "large", cost: 6)

        XCTAssertNil(cache.value(for: "large"))
        XCTAssertEqual(cache.value(for: "b"), "second")
        XCTAssertLessThanOrEqual(cache.totalCost, 5)
    }

    func testRenderCacheReplacementAndRemovalReleaseBudget() {
        let cache = BoundedRenderCache<String, String>(maximumCount: 2, maximumCost: 5)
        cache.insert("first", for: "a", cost: 4)
        cache.insert("replacement", for: "a", cost: 1)
        cache.insert("second", for: "b", cost: 4)
        XCTAssertEqual(cache.value(for: "a"), "replacement")
        XCTAssertEqual(cache.totalCost, 5)
        cache.removeValue(for: "b")
        XCTAssertEqual(cache.totalCost, 1)
        cache.removeAll()
        XCTAssertEqual(cache.count, 0)
        XCTAssertEqual(cache.totalCost, 0)
    }

    func testEmoticonIDRequiresAnExactASCIIDigitSuffix() {
        XCTAssertTrue(TiebaTextParser.isEmoticonID("image_emoticon"))
        XCTAssertTrue(TiebaTextParser.isEmoticonID("image_emoticon33"))
        for invalid in ["other_image_emoticon33", "image_emoticon33.png", "image_emoticon３３", "image_emoticon33\n"] {
            XCTAssertFalse(TiebaTextParser.isEmoticonID(invalid))
        }
    }

    func testCachedTextKeepsHTMLAndMediaModesIndependent() {
        let raw = "<b>标题</b> &amp; #(滑稽) [图片]"
        for _ in 0..<3 {
            XCTAssertEqual(TiebaTextParser.normalized(raw), "标题 & #(滑稽) [图片]")
            XCTAssertEqual(TiebaTextParser.feedSummary(raw, showingMedia: true), "标题 & #(滑稽)")
            XCTAssertEqual(TiebaTextParser.feedSummary(raw, showingMedia: false), "标题 & #(滑稽) [图片]")
            XCTAssertEqual(TiebaTextParser.segments(raw, parseHTML: false), [
                .text("<b>标题</b> &amp; "), .emoticon(name: "滑稽", id: nil), .text(" [图片]")
            ])
            XCTAssertEqual(TiebaTextParser.segments(raw), [
                .text("标题 & "), .emoticon(name: "滑稽", id: nil), .text(" [图片]")
            ])
        }
    }

    func testCachedFeedSummaryRetainsEscapedHTMLNormalization() {
        let raw = "&amp;amp;lt;b&amp;amp;gt;文字&amp;amp;lt;/b&amp;amp;gt; [图片]"
        for _ in 0..<3 {
            XCTAssertEqual(TiebaTextParser.feedSummary(raw, showingMedia: true), "文字")
        }
    }

    func testCachedTextCanBeReadConcurrently() {
        let raw = "<p>😀 &amp; <img src='image_emoticon33.png'> [图片]</p>"
        let expected: [TiebaTextParser.Segment] = [
            .text("😀 & "), .emoticon(name: "表情", id: "image_emoticon33"), .text(" [图片]")
        ]
        DispatchQueue.concurrentPerform(iterations: 40) { _ in
            XCTAssertEqual(TiebaTextParser.normalized(raw), "😀 & #(image_emoticon33) [图片]")
            XCTAssertEqual(TiebaTextParser.segments(raw), expected)
            XCTAssertEqual(TiebaTextParser.feedSummary(raw, showingMedia: true), "😀 & #(image_emoticon33)")
        }
    }
}
