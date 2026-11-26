import SwiftUI

/// Immutable route values are dispatched by the current native navigation controller.
enum AppRoute: Hashable {
    case forum(String, preview: ForumPreview? = nil)
    case thread(id: Int64, title: String, forumId: Int64,
                onlyLz: Bool = false, desc: Bool = false,
                preview: ThreadPreview? = nil)
    case user(uid: Int64, preview: UserPreview? = nil)
    case hot          // 热榜（HotPage）
    case concern      // 关注动态（ConcernPage）
    case homeFeed     // 进吧（HomePage：关注吧+推荐）
    case store        // 我的收藏（ThreadStorePage）
    case history      // 浏览历史（HistoryPage）
    case userPosts(uid: Int64, name: String, isThread: Bool) // TA 的帖子
    case topicList    // 热议话题列表
    case topicDetail(id: String, name: String)               // 热议话题详情
    case forumDetail(id: Int64, name: String)                // 吧详情
    case analysis(uid: Int64, name: String)                  // 发言分析
    case photoView(items: [PicViewItem], index: Int)         // 图片查看器
    case search                                              // 全局搜索（发现页 toolbar 进入）
    case forumSearch(name: String)                           // 吧内搜索（ForumSearchPostPage）
    case settings
    case settingsPage(SettingsRoute)
    case following(uid: Int64, isFollow: Bool)
    case userForums(uid: Int64)
    case myForums, editProfile, service
    case forumRule(id: Int64)
    case forumTab(forumId: Int64, forumName: String, tab: GeneralTabListPage.TabInfo)
    case floor(threadId: Int64, postId: Int64, forumId: Int64, forumName: String, floor: Int)

    var isThread: Bool {
        if case .thread = self { return true }
        return false
    }
}

/// Immutable metadata already present in a list; loading a thread never starts with an empty screen.
struct ThreadPreview: Hashable {
    var authorName = ""
    var authorAvatar = ""
    var forumName = ""
    var forumAvatar = ""
    var agreeNum: Int64 = 0
    var hasAgreed = false

    var initialAgreement: Tieba_Agree {
        var agreement = Tieba_Agree()
        agreement.agreeNum = max(0, agreeNum)
        agreement.hasAgree_p = hasAgreed ? 1 : 0
        return agreement
    }
}

/// Navigation metadata is available before the profile request, including while offline.
struct UserPreview: Hashable, Sendable {
    var username = ""
    var nickname = ""
    var portrait = ""

    init(username: String = "", nickname: String = "", portrait: String = "") {
        self.username = username
        self.nickname = nickname
        self.portrait = portrait
    }

    init(account: Account, user: Tieba_User? = nil) {
        username = user?.name ?? ""
        let nameShow = user?.nameShow ?? ""
        let userPortrait = user?.portrait ?? ""
        nickname = nameShow.isEmpty ? account.name : nameShow
        portrait = userPortrait.isEmpty ? account.portrait : userPortrait
    }
}

struct ThreadNavigationContext {
    let forumName: String
    var forumAvatar: String = ""

    var forumRoute: AppRoute? {
        let name = forumName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let preview = forumAvatar.isEmpty ? nil : ForumPreview(name: name, avatar: forumAvatar)
        return .forum(name, preview: preview)
    }
}
