import XCTest
@testable import TiebaArc

final class P58ForumHistoryAndSortTests: XCTestCase {
    @MainActor
    func testForumSortMemoryDefaultsToDisabledAndReplyTime() {
        let suite = "com.tieba.arc.tests.p58.sort-default.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = AppPreferences(defaults: defaults)
        let memory = preferences.forumSortMemory(accountUID: "account-a", forumName: " 测试吧 ")

        XCTAssertFalse(memory.enabled)
        XCTAssertEqual(memory.sort, 0)
    }

    @MainActor
    func testForumSortMemoryPersistsPerAccountAndForum() {
        let suite = "com.tieba.arc.tests.p58.sort-persist.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        do {
            let preferences = AppPreferences(defaults: defaults)
            preferences.setForumSortMemory(enabled: true, currentSort: 1,
                                            accountUID: "account-a", forumName: "测试吧")
            preferences.rememberForumSort(0, accountUID: "account-a", forumName: "另一个吧")
            preferences.setForumSortMemory(enabled: true, currentSort: 0,
                                            accountUID: "account-b", forumName: "测试吧")
        }

        let reopened = AppPreferences(defaults: defaults)
        XCTAssertEqual(reopened.forumSortMemory(accountUID: "account-a", forumName: " 测试吧 "),
                       ForumSortMemory(enabled: true, sort: 1))
        XCTAssertEqual(reopened.forumSortMemory(accountUID: "account-a", forumName: "另一个吧"),
                       ForumSortMemory(enabled: false, sort: 0))
        XCTAssertEqual(reopened.forumSortMemory(accountUID: "account-b", forumName: "测试吧"),
                       ForumSortMemory(enabled: true, sort: 0))
    }

    @MainActor
    func testDisablingForumSortMemoryForgetsOnlyThatForum() {
        let suite = "com.tieba.arc.tests.p58.sort-disable.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = AppPreferences(defaults: defaults)
        preferences.setForumSortMemory(enabled: true, currentSort: 1,
                                        accountUID: "account-a", forumName: "测试吧")
        preferences.setForumSortMemory(enabled: true, currentSort: 1,
                                        accountUID: "account-a", forumName: "保留吧")
        preferences.setForumSortMemory(enabled: false, currentSort: 1,
                                        accountUID: "account-a", forumName: "测试吧")

        XCTAssertEqual(preferences.forumSortMemory(accountUID: "account-a", forumName: "测试吧"),
                       ForumSortMemory(enabled: false, sort: 0))
        XCTAssertEqual(preferences.forumSortMemory(accountUID: "account-a", forumName: "保留吧"),
                       ForumSortMemory(enabled: true, sort: 1))
    }

    func testRecentForumsFallBackToNewestLocalVisitsWhenRemoteIsEmpty() {
        let local = [
            HistoryStore.Item(type: 1, id: "较早吧", title: "较早吧", subtitle: "较早简介",
                              avatar: "old.png", timestamp: 10),
            HistoryStore.Item(type: 1, id: "最近吧", title: "最近吧", subtitle: "最近简介",
                              avatar: "new.png", timestamp: 20),
            HistoryStore.Item(type: 2, id: "123", title: "帖子", subtitle: "最近吧",
                              avatar: "thread.png", timestamp: 30)
        ]

        let entries = RecentForumHistory.merged(local: local, remote: [])

        XCTAssertEqual(entries.map(\.name), ["最近吧", "较早吧"])
        XCTAssertEqual(entries.first?.avatar, "new.png")
        XCTAssertEqual(entries.first?.intro, "最近简介")
    }

    func testRecentForumsMergeRemoteMetadataWithoutDuplicatingLocalVisits() {
        let local = [
            HistoryStore.Item(type: 1, id: "测试吧", title: "测试吧", subtitle: "本地简介",
                              avatar: "", timestamp: 20)
        ]
        var remote = Tieba_HistoryForumInfo()
        remote.forumID = 58
        remote.forumName = " 测试吧 "
        remote.avatar = "remote.png"
        remote.levelID = 7
        var extra = Tieba_HistoryForumInfo()
        extra.forumID = 59
        extra.forumName = "远端吧"
        extra.avatar = "extra.png"

        let entries = RecentForumHistory.merged(local: local, remote: [remote, extra])

        XCTAssertEqual(entries.map(\.name), ["测试吧", "远端吧"])
        XCTAssertEqual(entries.first?.forumID, 58)
        XCTAssertEqual(entries.first?.avatar, "remote.png")
        XCTAssertEqual(entries.first?.level, 7)
        XCTAssertEqual(entries.first?.intro, "本地简介")
    }
}
