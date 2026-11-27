import SwiftUI

/// 用户主页（对应 Android `ui/page/user/UserProfilePage`）
/// 接口：`/c/u/user/profile?cmd=303012`（V12 通道）
@MainActor
struct UserProfilePage: View {
    let uid: Int64
    var preview: UserPreview? = nil

    @Environment(AppState.self) private var appState
    @Environment(\.openTiebaRoute) private var openRoute
    @ObservedObject private var blocker = BlockManager.shared
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var data: Tieba_Profile_ProfileResponseData?
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var toast: String?
    @State private var showReplyDisabled = false
    @State private var followBusy = false
    @State private var requestGeneration = RequestGeneration()

    // MARK: 内容 tab（Android UserPage pages：threads/posts/concern_forums，后两个仅自己）
    enum UpTab: String, CaseIterable, Hashable {
        case threads = "主题贴"
        case replies = "回帖"
        case forums = "关注的吧"
    }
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
            if let data {
                content(data)
            } else {
                List {
                    Section { identityHeader }
                    Section {
                        if let errorText {
                            Label(errorText, systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        if isLoading {
                            HStack(spacing: 10) { ProgressView(); Text("正在加载用户资料") }
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Button(errorText == nil ? "加载用户资料" : "重试") { Task { await load() } }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .refreshable { await load() }
            }
        }
        .navigationTitle(identity.name)
        .navigationBarTitleDisplayMode(.inline)
        .background(CommunityDesign.background)
        .toast($toast)
        .alert("拉黑范围", isPresented: $showBlackDialog) {
            Button("保存") { Task { await saveBlackInfo() } }
            Button("取消", role: .cancel) { }
        } message: {
            Text("禁止 TA 关注 / 互动 / 私信（perm_list 将提交到 setUserBlack）")
        }
        .task(id: "\(uid)-\(appState.account?.uid ?? "")") { await load() }
        .task(id: "\(uid)-\(appState.account?.uid ?? "")-\(upTab.rawValue)") { await loadUpTab(upTab) }
    }

    private var identity: UserProfileIdentity {
        UserProfileIdentity(uid: uid, preview: preview, account: appState.account,
                            user: data?.user, showBoth: prefs.showBothUsernameAndNickname)
    }

    private var identityHeader: some View {
        HStack(spacing: 14) {
            AvatarView(url: Tieba_ThreadInfo.portraitURL(identity.portrait), size: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text(identity.name).font(.headline)
                if let intro = data?.user.intro, !intro.isEmpty {
                    EmoticonText(text: intro, font: .footnote, pointSize: 13,
                                 color: .secondary, lineLimit: 3)
                }
                Text("UID：\(identity.uid)").font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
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
                identityHeader

                HStack(spacing: 0) {
                    Button { openRoute(.following(uid: uid, isFollow: true)) } label: {
                        stat("关注", data.user.concernNum)
                    }
                    .frame(maxWidth: .infinity)
                    Divider().frame(height: 28)
                    Button { openRoute(.following(uid: uid, isFollow: false)) } label: {
                        stat("粉丝", data.user.fansNum)
                    }
                    .frame(maxWidth: .infinity)
                    Divider().frame(height: 28)
                    Button { openRoute(.userPosts(uid: uid, name: displayName(data), isThread: true)) } label: {
                        stat("发帖", data.user.postNum)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }

            if let errorText {
                Section {
                    Text(errorText).font(.footnote).foregroundStyle(.secondary)
                    Button("重新加载资料") { Task { await load() } }
                }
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
                    TiebaRouteLink(value: AppRoute.userPosts(uid: uid, name: displayName(data), isThread: true)) {
                        CommunityIconLabel(title: "TA 的主题贴", systemImage: "doc.text")
                    }
                    TiebaRouteLink(value: AppRoute.userPosts(uid: uid, name: displayName(data), isThread: false)) {
                        CommunityIconLabel(title: "TA 的回复", systemImage: "bubble.right")
                    }
                    TiebaRouteLink(value: AppRoute.following(uid: uid, isFollow: true)) {
                        CommunityIconLabel(title: "关注 \(shortNum(Int64(data.user.concernNum)))", systemImage: "person.badge.plus")
                    }
                    TiebaRouteLink(value: AppRoute.following(uid: uid, isFollow: false)) {
                        CommunityIconLabel(title: "粉丝 \(shortNum(Int64(data.user.fansNum)))", systemImage: "person.2")
                    }
                    TiebaRouteLink(value: AppRoute.userForums(uid: uid)) {
                        CommunityIconLabel(title: "TA 关注的吧", systemImage: "square.grid.2x2")
                    }
                }
                TiebaRouteLink(value: AppRoute.analysis(uid: uid, name: displayName(data))) {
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
                        TiebaRouteLink(value: AppRoute.thread(id: Int64(bitPattern: post.threadID),
                                                             title: post.title,
                                                             forumId: Int64(bitPattern: post.forumID))) {
                            VStack(alignment: .leading, spacing: 4) {
                                EmoticonText(text: post.title, font: .headline, pointSize: 17, lineLimit: 2)
                                if !post.contentThread.isEmpty {
                                    EmoticonText(text: post.contentThread, font: .subheadline, pointSize: 15,
                                                 color: .secondary, lineLimit: 3)
                                }
                                HStack(spacing: 8) {
                                    if !post.forumName.isEmpty {
                                        Text(forumDisplayName(post.forumName)).font(.caption2).foregroundStyle(.blue)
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
    private var isSelfProfile: Bool { uid > 0 && uid == selfUid }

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
                    TiebaRouteLink(value: AppRoute.thread(id: Int64(bitPattern: post.threadID),
                                                         title: post.title,
                                                         forumId: Int64(bitPattern: post.forumID))) {
                        VStack(alignment: .leading, spacing: 4) {
                            EmoticonText(text: post.title.isEmpty ? post.contentThread : post.title,
                                         font: .headline, pointSize: 17, lineLimit: 2)
                            if !post.title.isEmpty, !post.contentThread.isEmpty {
                                EmoticonText(text: post.contentThread, font: .subheadline, pointSize: 15,
                                             color: .secondary, lineLimit: 3)
                            }
                            HStack(spacing: 8) {
                                if !post.forumName.isEmpty {
                                    Text(forumDisplayName(post.forumName)).font(.caption2).foregroundStyle(.blue)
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
                    TiebaRouteLink(value: AppRoute.thread(id: Int64(reply.threadId ?? "") ?? 0,
                                                         title: reply.title ?? "",
                                                         forumId: reply.forumId ?? 0)) {
                        VStack(alignment: .leading, spacing: 4) {
                            EmoticonText(text: reply.content ?? "", font: .body, pointSize: 17, lineLimit: 3)
                            HStack(spacing: 8) {
                                if let fname = reply.forumName, !fname.isEmpty {
                                    Text(forumDisplayName(fname)).font(.caption2).foregroundStyle(.blue)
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
                    TiebaRouteLink(value: AppRoute.forum(f.name)) {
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
        UserProfileIdentity(uid: uid, preview: preview, account: appState.account,
                            user: data.user, showBoth: prefs.showBothUsernameAndNickname).name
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
        guard uid > 0 else {
            isLoading = false
            errorText = "用户 UID 无效，无法加载资料"
            return
        }
        isLoading = true
        errorText = nil
        defer {
            if requestGeneration.isCurrent(generation) {
                isLoading = false
                if Task.isCancelled, data == nil, errorText == nil {
                    errorText = "加载已中断，请重试"
                }
            }
        }
        let selfUid = account.flatMap { Int64($0.uid) } ?? 0
        do {
            let response = try await TiebaEndpoints.userProfile(
                client: .shared, uid: uid, selfUid: selfUid, isSelf: uid == selfUid)
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            try UserProfileIdentity.validate(response, targetUID: uid)
            data = response
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
            errorText = error.localizedDescription
        }
    }
}
