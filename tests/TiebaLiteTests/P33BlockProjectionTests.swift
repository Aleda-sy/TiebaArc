import XCTest
@testable import TiebaLite

final class P33BlockProjectionTests: XCTestCase {
    @MainActor
    private func withManager(_ stored: [BlockManager.Block] = [],
                             _ body: (BlockManager, UserDefaults) throws -> Void) throws {
        let suite = "TiebaLite.P33BlockProjectionTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(try JSONEncoder().encode(stored), forKey: "tieba.blocklist")
        try body(BlockManager(defaults: defaults), defaults)
    }

    private func thread(_ id: Int64, forum: String = "正常吧", authorID: Int64 = 0,
                        username: String = "", video: Bool = false) -> Tieba_ThreadInfo {
        var value = Tieba_ThreadInfo()
        value.id = id
        value.forumName = forum
        value.authorID = authorID
        value.author.name = username
        value.title = "关键词不会屏蔽整个帖子"
        if video { value.videoInfo.thumbnailURL = "https://example.com/video.jpg" }
        return value
    }

    @MainActor
    func testCachedRuleListsAndIndexesRefreshAfterAddRemoveAndReload() throws {
        try withManager { manager, defaults in
            XCTAssertTrue(manager.addUser(category: BlockManager.categoryBlackList, username: "作者", uid: "42"))
            XCTAssertTrue(manager.addForum(name: " 测试吧 "))
            XCTAssertTrue(manager.add(category: BlockManager.categoryWhiteList, keywords: ["保留白名单"], isRegex: false))
            XCTAssertEqual(manager.blackList.count, 2)
            XCTAssertEqual(manager.whiteList.count, 1)
            XCTAssertTrue(manager.shouldBlock(userId: 42, userName: nil))
            XCTAssertTrue(manager.shouldBlock(userId: 0, userName: "作者"))
            XCTAssertTrue(manager.shouldBlock(forumName: " 测试吧 "))
            XCTAssertFalse(manager.shouldBlock(content: "保留白名单"))

            let forum = try XCTUnwrap(manager.blackList.first { $0.type == BlockManager.typeForum })
            manager.remove(id: forum.id)
            XCTAssertFalse(manager.shouldBlock(forumName: "测试吧"))
            let reloaded = BlockManager(defaults: defaults)
            XCTAssertEqual(reloaded.blocks, manager.blocks)
            XCTAssertEqual(reloaded.blackList.count, 1)
            XCTAssertEqual(reloaded.whiteList.count, 1)
            XCTAssertTrue(reloaded.shouldBlock(userId: 42, userName: nil))
            XCTAssertFalse(reloaded.shouldBlock(forumName: "测试吧"))
        }
    }

    @MainActor
    func testLoadedRulesPreserveExactMatchingAndCategoryTypeSemantics() throws {
        let stored = [
            BlockManager.Block(id: 1, category: 10, type: 1, keywords: ["不是关键词"], username: "精确名字",
                               uid: "00123", isRegex: false),
            BlockManager.Block(id: 2, category: 10, type: 1, keywords: nil, username: "正则用户",
                               uid: "456", isRegex: true),
            BlockManager.Block(id: 3, category: 11, type: 1, keywords: nil, username: "白名单用户",
                               uid: "789", isRegex: false),
            BlockManager.Block(id: 4, category: 10, type: 2, keywords: ["精确吧", " 带空格吧 "], username: nil,
                               uid: nil, isRegex: true)
        ]
        try withManager(stored) { manager, _ in
            XCTAssertFalse(manager.shouldBlock(userId: 123, userName: nil))
            XCTAssertTrue(manager.shouldBlock(userId: 0, userName: "精确名字"))
            XCTAssertFalse(manager.shouldBlock(userId: 0, userName: " 精确名字 "))
            XCTAssertFalse(manager.shouldBlock(userId: 456, userName: "正则用户"))
            XCTAssertFalse(manager.shouldBlock(userId: 789, userName: "白名单用户"))
            XCTAssertFalse(manager.shouldBlock(userId: 0, userName: ""))
            XCTAssertFalse(manager.shouldBlock(content: "不是关键词"))
            XCTAssertTrue(manager.shouldBlock(forumName: " 精确吧 "))
            XCTAssertFalse(manager.shouldBlock(forumName: "精确吧的其他吧"))
            XCTAssertFalse(manager.shouldBlock(forumName: " 带空格吧 "))
        }
    }

    @MainActor
    func testCompiledRegexAndLiteralKeywordsPreserveMatchingAndRefreshOnRemoval() throws {
        let stored = [
            BlockManager.Block(id: 1, category: 10, type: 0, keywords: ["[", "   "], username: nil, uid: nil, isRegex: true),
            BlockManager.Block(id: 2, category: 10, type: 0, keywords: ["^😀加[Vv]信"], username: nil, uid: nil, isRegex: true),
            BlockManager.Block(id: 3, category: 10, type: 0, keywords: [" 广告 "], username: nil, uid: nil, isRegex: false)
        ]
        try withManager(stored) { manager, _ in
            XCTAssertTrue(manager.shouldBlock(content: "😀加v信聊"))
            XCTAssertFalse(manager.shouldBlock(content: "前缀😀加v信聊"))
            XCTAssertTrue(manager.shouldBlock(content: "这是 广告 评论"))
            XCTAssertFalse(manager.shouldBlock(content: "这是广告评论"))
            XCTAssertFalse(manager.shouldBlock(content: "正常内容"))
            XCTAssertFalse(manager.shouldBlock(content: ""))
            manager.remove(id: 2)
            XCTAssertFalse(manager.shouldBlock(content: "😀加v信聊"))
        }
    }

    @MainActor
    func testProjectionKeepsOrderAndCachesForumAndAuthorBlockFlags() throws {
        try withManager { manager, _ in
            XCTAssertTrue(manager.addForum(name: "屏蔽吧"))
            XCTAssertTrue(manager.addUser(category: BlockManager.categoryBlackList, username: "屏蔽作者", uid: "42"))
            XCTAssertTrue(manager.add(category: BlockManager.categoryBlackList, keywords: ["关键词"], isRegex: false))
            var fallbackAuthor = thread(3)
            fallbackAuthor.author.id = 42
            let source = [thread(1), thread(2, forum: "屏蔽吧"), fallbackAuthor,
                          thread(4, username: "屏蔽作者"), thread(5, video: true)]
            let rows = manager.projectThreads(source, blockVideo: false, hideBlockedContent: false)
            XCTAssertEqual(rows.map(\.id), [1, 2, 3, 4, 5])
            XCTAssertEqual(rows.map(\.blocked), [false, true, true, true, false])
            XCTAssertEqual(rows.map(\.thread), source)
            XCTAssertEqual(manager.projectThreads(source, blockVideo: true, hideBlockedContent: false).map(\.id), [1, 2, 3, 4])
            XCTAssertEqual(manager.projectThreads(source, blockVideo: false, hideBlockedContent: true).map(\.id), [1, 5])
            XCTAssertEqual(manager.projectThreads(source, blockVideo: true, hideBlockedContent: true).map(\.id), [1])
            XCTAssertTrue(manager.projectThreads([], blockVideo: false, hideBlockedContent: false).isEmpty)
        }
    }

    @MainActor
    func testProjectionReflectsRuleChangesAndAuthorFallbacks() throws {
        try withManager { manager, _ in
            var value = thread(1)
            value.author.id = 42
            value.author.nameShow = "昵称"
            XCTAssertEqual(manager.projectThreads([value], blockVideo: false, hideBlockedContent: false).map(\.blocked), [false])
            XCTAssertTrue(manager.addUser(category: BlockManager.categoryBlackList, username: "昵称", uid: ""))
            XCTAssertEqual(manager.projectThreads([value], blockVideo: false, hideBlockedContent: false).map(\.blocked), [true])
            let user = try XCTUnwrap(manager.blackList.first)
            manager.remove(id: user.id)
            XCTAssertEqual(manager.projectThreads([value], blockVideo: false, hideBlockedContent: false).map(\.blocked), [false])
        }
    }
}
