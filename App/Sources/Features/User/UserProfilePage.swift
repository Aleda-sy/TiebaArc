import SwiftUI

/// 用户主页（对应 Android `ui/page/user/UserProfilePage`）
/// 接口：`/c/u/user/profile?cmd=303012`（V12 通道）
@MainActor
struct UserProfilePage: View {
    let uid: Int64

    @EnvironmentObject private var appState: AppState
    @ObservedObject private var blocker = BlockManager.shared
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data: Tieba_Profile_ProfileResponseData?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var toast: String?
    @State private var showReplyDisabled = false
    @State private var statDestination: StatDestination?
    @State private var followBusy = false
    @State private var requestGeneration = RequestGeneration()

    // MARK: 内容 tab（Android UserPage pages：threads/posts/concern_forums，后两个仅自己）
    enum UpTab: String, CaseIterable, Hashable {
        case threads = "主题贴"
        case replies = "回帖"
        case forums = "关注的吧"
    }
    private enum StatDestination: Hashable { case following, fans, posts }
    @State private var upTab: UpTab = .threads
    @State private var upPosts: [Tieba_PostInfoList] = []
    @State private var upReplies: [UserReplyItem] = []
    @State private var upForums: [MyForumsView.LikeForum] = []
    @State private var upLoading: Set<UpTab> = []
    @State private var upLoaded: Set<UpTab> = []
    @State private var upContentUID: String?
    @State private var upGenerations: [UpTab: UInt64] = [:]
    @State private var upErrors: [UpTab: String] = [:]

    private var tabSelection: Binding<UpTab> {
        Binding(get: { upTab }, set: { value in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { upTab = value }
        })
    }

    var body: some View {
        Group {
            if isLoading && data == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, data == nil {
                UnavailableView(title: "加载失败", systemImage: "person.crop.circle.badge.exclamationmark",
                                description: err, retry: { Task { await load() } })
            } else if let data {
                content(data)
            }
        }
        .navigationTitle(data.map(displayName) ?? "用户主页")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .background(CommunityDesign.background)
        .toast($toast)
        .alert("拉黑范围", isPresented: $showBlackDialog) {
            Button("保存") { Task { await saveBlackInfo() } }
            Button("取消", role: .cancel) { }
        } message: {
            Text("禁止 TA 关注 / 互动 / 私信（perm_list 将提交到 setUserBlack）")
        }
        .navigationDestination(item: $statDestination) { destination in
            Group {
                switch destination {
                case .following: FollowListView(isFollow: true, uid: uid)
                case .fans: FollowListView(isFollow: false, uid: uid)
                case .posts: UserPostListPage(uid: uid, name: data.map(displayName) ?? "", isThread: true)
                }
            }
            .toolbar(.hidden, for: .tabBar)
        }
        .task(id: appState.account?.uid) { await load() }
        .task(id: "\(appState.account?.uid ?? "")-\(upTab.rawValue)") { await loadUpTab(upTab) }
    }

    @ViewBuilder
    private func content(_ data: Tieba_Profile_ProfileResponseData) -> some View {
        profileList(data, tab: upTab)
            .safeAreaInset(edge: .top, spacing: 0) {
                if isSelfProfile {
                    Picker("内容", selection: tabSelection) {
                        ForEach(UpTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(CommunityDesign.background)
                }
            }
    }

    private func profileList(_ data: Tieba_Profile_ProfileResponseData, tab: UpTab) -> some View {
        List {
            Section {
                HStack(spacing: 14) {
                    AvatarView(url: Tieba_ThreadInfo.portraitURL(data.user.portrait), size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(displayName(data))
                            .font(.headline)
                        if !data.user.intro.isEmpty {
                            EmoticonText(text: data.user.intro, font: .footnote, pointSize: 13,
                                         color: .secondary, lineLimit: 3)
                        }
                        Text("ID: \(data.user.id)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 8)

                HStack(spacing: 0) {
                    Button { statDestination = .following } label: { stat("关注", data.user.concernNum) }
                        .frame(maxWidth: .infinity)
                    Divider().frame(height: 28)
                    Button { statDestination = .fans } label: { stat("粉丝", data.user.fansNum) }
                        .frame(maxWidth: .infinity)
                    Divider().frame(height: 28)
                    Button { statDestination = .posts } label: { stat("发帖", data.user.postNum) }
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            // 内容 tab（对齐 Android UserPage ScrollableTabRow：主题贴/回帖/关注的吧，
            // 后两个仅自己可见——Android takeIf { isSelf }）
            if isSelfProfile {
                Section {
                    upTabContent(tab)
                }
            }

            // 操作区（对齐 Android：TA的帖子、互动分析、拉黑；自己时列表已在 tab 内不再重复）
            Section {
                if !isSelfProfile {
                    NavigationLink {
                        UserPostListPage(uid: uid, name: displayName(data), isThread: true)
                    } label: {
                        CommunityIconLabel(title: "TA 的主题贴", systemImage: "doc.text")
                    }
                    NavigationLink {
                        UserPostListPage(uid: uid, name: displayName(data), isThread: false)
                    } label: {
                        CommunityIconLabel(title: "TA 的回复", systemImage: "bubble.right")
                    }
                    NavigationLink {
                        FollowListView(isFollow: true, uid: uid)
                    } label: {
                        CommunityIconLabel(title: "关注 \(shortNum(Int64(data.user.concernNum)))", systemImage: "person.badge.plus")
                    }
                    NavigationLink {
                        FollowListView(isFollow: false, uid: uid)
                    } label: {
                        CommunityIconLabel(title: "粉丝 \(shortNum(Int64(data.user.fansNum)))", systemImage: "person.2")
                    }
                    NavigationLink {
                        UserLikeForumListPage(uid: uid)
                    } label: {
                        CommunityIconLabel(title: "TA 关注的吧", systemImage: "square.grid.2x2")
                    }
                }
                NavigationLink {
                    PostAnalysisPage(uid: uid, name: displayName(data))
                } label: {
                    CommunityIconLabel(title: "发言分析", systemImage: "chart.bar", tint: .teal)
                }
                if !isSelfProfile {
                    Button {
                        let name = data.user.name.isEmpty ? data.user.nameShow : data.user.name
                        let added = blocker.addUser(category: BlockManager.categoryBlackList,
                                                    username: name, uid: String(uid))
                        toast = added ? "已添加到黑名单" : "该用户已在黑名单中"
                    } label: {
                        CommunityIconLabel(title: "添加到黑名单", systemImage: "person.crop.circle.badge.minus", tint: .orange)
                    }
                    Button {
                        Task { await loadBlackInfo() }
                    } label: {
                        CommunityIconLabel(title: "禁止互动范围", systemImage: "nosign", tint: .red)
                    }
                }
            }

            if !isSelfProfile, !data.postList.isEmpty {
                Section("最近发帖") {
                    ForEach(Array(data.postList.enumerated()), id: \.offset) { _, post in
                        NavigationLink {
                            ThreadPage(threadID: Int64(bitPattern: post.threadID),
                                       title: post.title,
                                       forumId: Int64(bitPattern: post.forumID))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                EmoticonText(text: post.title, font: .headline, pointSize: 17, lineLimit: 2)
                                if !post.contentThread.isEmpty {
                                    EmoticonText(text: post.contentThread, font: .subheadline, pointSize: 15,
                                                 color: .secondary, lineLimit: 3)
                                }
                                HStack(spacing: 8) {
                                    if !post.forumName.isEmpty {
                                        Text(post.forumName).font(.caption2).foregroundStyle(.blue)
                                    }
                                    Text(relativeTime(fromUnixSeconds: Int64(post.createTime)))
                                        .font(.caption2).foregroundStyle(.secondary)
                                    Text("回复 \(post.replyNum)").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(CommunityDesign.background)
        .floatingScrollEdge(.vertical)
        .refreshable {
            await load()
            if isSelfProfile { await loadUpTab(tab, force: true) }
        }
        .toolbar {
            // 非自己主页时显示关注/取关（对应 Android followFlow/unfollowFlow）
            if !isSelfProfile {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await toggleFollow(data) }
                    } label: {
                        Label(isFollowing ? "取关" : "关注",
                              systemImage: isFollowing ? "person.badge.minus" : "person.badge.plus")
                            .font(.footnote)
                    }
                    .disabled(followBusy)
                }
            }
        }
    }

    private var selfUid: Int64 { Int64(appState.account?.uid ?? "") ?? 0 }
    private var isSelfProfile: Bool { uid == selfUid }

    // MARK: 内容 tab 数据与行

    private func loadUpTab(_ tab: UpTab, force: Bool = false) async {
        guard !Task.isCancelled, isSelfProfile, let account = appState.account else { return }
        if upContentUID != account.uid {
            upContentUID = account.uid
            upPosts = []
            upReplies = []
            upForums = []
            upLoaded = []
            upErrors = [:]
            upLoading = []
        }
        guard force || !upLoaded.contains(tab) else { return }
        let generation = (upGenerations[tab] ?? 0) &+ 1
        upGenerations[tab] = generation
        upLoading.insert(tab)
        upErrors[tab] = nil
        defer {
            if upGenerations[tab] == generation { upLoading.remove(tab) }
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && appState.account == account && upGenerations[tab] == generation
        }
        do {
            switch tab {
            case .threads:
                let response = try await TiebaExtraEndpoints.userPost(
                    client: .shared, uid: uid, page: 1, isThread: true)
                guard isCurrent() else { return }
                upPosts = response.postList
            case .replies:
                let response = try await UserReplyMirror.fetch(uid: uid, page: 1)
                guard isCurrent() else { return }
                upReplies = response
            case .forums:
                let response = try await MyForumsView.fetchLikeForums(uid: uid)
                guard isCurrent() else { return }
                upForums = response
            }
            upLoaded.insert(tab)
        } catch {
            guard isCurrent() else { return }
            upErrors[tab] = error.localizedDescription
        }
    }

    private func hasContent(for tab: UpTab) -> Bool {
        switch tab {
        case .threads: return !upPosts.isEmpty
        case .replies: return !upReplies.isEmpty
        case .forums: return !upForums.isEmpty
        }
    }

    @ViewBuilder
    private func upTabContent(_ tab: UpTab) -> some View {
        if upLoading.contains(tab), !hasContent(for: tab) {
            HStack { Spacer(); ProgressView(); Spacer() }
                .padding(.vertical, 12)
        } else if let error = upErrors[tab] {
            Button {
                Task { await loadUpTab(tab) }
            } label: {
                Label("加载失败，轻点重试：\(error)", systemImage: "arrow.clockwise")
                    .font(.footnote)
            }
        } else {
            switch tab {
            case .threads:
                if upPosts.isEmpty {
                    Text("暂无主题贴").font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                ForEach(Array(upPosts.prefix(20).enumerated()), id: \.offset) { _, post in
                    NavigationLink {
                        RouteView(route: .thread(id: Int64(bitPattern: post.threadID),
                                                 title: post.title,
                                                 forumId: Int64(bitPattern: post.forumID)))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            EmoticonText(text: post.title.isEmpty ? post.contentThread : post.title,
                                         font: .headline, pointSize: 17, lineLimit: 2)
                            if !post.title.isEmpty, !post.contentThread.isEmpty {
                                EmoticonText(text: post.contentThread, font: .subheadline, pointSize: 15,
                                             color: .secondary, lineLimit: 3)
                            }
                            HStack(spacing: 8) {
                                if !post.forumName.isEmpty {
                                    Text(post.forumName).font(.caption2).foregroundStyle(.blue)
                                }
                                Text(relativeTime(fromUnixSeconds: Int64(post.createTime)))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            case .replies:
                if upReplies.isEmpty {
                    Text("暂无回帖").font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                ForEach(Array(upReplies.prefix(20).enumerated()), id: \.offset) { _, reply in
                    NavigationLink {
                        RouteView(route: .thread(id: Int64(reply.threadId ?? "") ?? 0,
                                                 title: reply.title ?? "",
                                                 forumId: reply.forumId ?? 0))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            EmoticonText(text: reply.content ?? "", font: .body, pointSize: 17, lineLimit: 3)
                            HStack(spacing: 8) {
                                if let fname = reply.forumName, !fname.isEmpty {
                                    Text(fname).font(.caption2).foregroundStyle(.blue)
                                }
                                Text(relativeTime(fromUnixSeconds: reply.createTime ?? 0))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            case .forums:
                if upForums.isEmpty {
                    Text("暂无关注的吧").font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                ForEach(upForums) { f in
                    NavigationLink {
                        RouteView(route: .forum(f.name))
                    } label: {
                        HStack(spacing: 10) {
                            AvatarView(url: tiebaImageURL(f.avatar), size: 32)
                            Text(f.name).font(.subheadline)
                            Spacer()
                            Text("\(f.levelId)级").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
    /// Android User.has_concerned = 1 表示已关注
    private var isFollowing: Bool { data?.user.hasConcerned_p == 1 }

    // MARK: 拉黑（对应 Android PermissionSettingDialog + setUserBlack）

    @State private var showBlackDialog = false
    @State private var perm = PermissionList()
    @State private var permLoaded = false

    private func loadBlackInfo() async {
        guard appState.isLoggedIn else { toast = "请先登录"; return }
        do {
            perm = try await TiebaWriteEndpoints.getUserBlackInfo(blackUid: uid)
            permLoaded = true
            showBlackDialog = true
        } catch {
            toast = error.localizedDescription
        }
    }

    private func saveBlackInfo() async {
        guard let account = appState.account else { return }
        if AppPreferences.shared.safeMode { toast = "安全模式已开启，写操作被拦截"; return }
        do {
            try await TiebaWriteEndpoints.setUserBlack(blackUid: uid, tbs: account.tbs, perm: perm)
            toast = "已保存拉黑范围"
        } catch {
            toast = error.localizedDescription
        }
    }

    private func displayName(_ data: Tieba_Profile_ProfileResponseData) -> String {
        let name = displayAccountName(username: data.user.name, nickname: data.user.nameShow,
                                      showBoth: prefs.showBothUsernameAndNickname)
        return name.isEmpty ? "贴吧用户" : name
    }

    private func toggleFollow(_ data: Tieba_Profile_ProfileResponseData) async {
        guard appState.isLoggedIn, let account = appState.account else { toast = "请先登录"; return }
        guard !followBusy else { return }
        let portrait = data.user.portrait
        guard !portrait.isEmpty else { toast = "无法获取用户标识"; return }
        followBusy = true
        let targetFollowing = !isFollowing
        defer { followBusy = false }
        do {
            if !targetFollowing {
                try await TiebaWriteEndpoints.unfollowUser(portrait: portrait)
            } else {
                try await TiebaWriteEndpoints.followUser(portrait: portrait)
            }
            guard !Task.isCancelled, appState.account == account else { return }
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                self.data?.user.hasConcerned_p = targetFollowing ? 1 : 0
                toast = targetFollowing ? "关注成功" : "已取消关注"
            }
        } catch {
            guard !Task.isCancelled, appState.account == account else { return }
            toast = error.localizedDescription
        }
    }

    private func stat(_ title: String, _ value: Int32) -> some View {
        VStack(spacing: 4) {
            Text(shortNum(Int64(value)))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        let account = appState.account
        isLoading = true
        errorText = nil
        defer {
            if requestGeneration.isCurrent(generation) { isLoading = false }
        }
        let selfUid = account.flatMap { Int64($0.uid) } ?? 0
        do {
            let response = try await TiebaEndpoints.userProfile(
                client: .shared, uid: uid, selfUid: selfUid, isSelf: uid == selfUid)
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            data = response
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            errorText = error.localizedDescription
        }
    }
}
