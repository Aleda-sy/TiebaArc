import Foundation

func forumDisplayName(_ rawName: String, fallback: String = "") -> String {
    let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return fallback }
    return name.hasSuffix("吧") ? name : name + "吧"
}

/// A route carries only immutable display metadata, never an account or response object.
struct ForumPreview: Hashable, Sendable {
    let id: Int64
    let name: String
    let avatar: String
    let level: Int32
    let intro: String

    init(id: Int64 = 0, name: String, avatar: String = "", level: Int32 = 0,
         intro: String = "") {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.avatar = avatar.trimmingCharacters(in: .whitespacesAndNewlines)
        self.level = max(0, level)
        self.intro = intro.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init(forum: Tieba_ForumRecommend_LikeForum) {
        self.init(id: forum.forumID, name: forum.forumName, avatar: forum.avatar,
                  level: forum.levelID, intro: forum.content)
    }

    init(history: Tieba_HistoryForumInfo) {
        self.init(id: history.forumID, name: history.forumName, avatar: history.avatar, level: history.levelID)
    }

    init(thread: Tieba_ThreadInfo, cachedAvatar: String = "") {
        let avatar = tiebaImageURL(thread.forumInfo.avatar) == nil ? cachedAvatar : thread.forumInfo.avatar
        self.init(id: thread.forumID != 0 ? thread.forumID : thread.forumInfo.id,
                  name: thread.forumName.isEmpty ? thread.forumInfo.name : thread.forumName,
                  avatar: avatar)
    }
}

struct ForumHeaderStatistics: Equatable, Sendable {
    let memberCount: Int64
    let postCount: Int64

    var text: String {
        "关注 \(shortNum(max(0, memberCount))) · 帖子 \(shortNum(max(0, postCount)))"
    }
}

extension ForumAvatarCache {
    func prewarm(threads: [Tieba_ThreadInfo]) {
        for thread in threads {
            let name = thread.forumName.isEmpty ? thread.forumInfo.name : thread.forumName
            remember(name: name, avatar: thread.forumInfo.avatar)
        }
    }

    func prewarm(directory: ForumTabSnapshot) {
        for forum in directory.likeForums { remember(name: forum.forumName, avatar: forum.avatar) }
        for forum in directory.historyForums { remember(name: forum.forumName, avatar: forum.avatar) }
    }

    func prewarm(forumPage: Tieba_FrsPage_FrsPageResponseData, forumName: String) {
        remember(name: forumName, avatar: forumPage.forum.avatar)
        prewarm(threads: forumPage.threadList)
    }
}
