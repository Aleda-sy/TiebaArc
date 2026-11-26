import SwiftUI

@MainActor
struct ProfileView: View {
    @Binding var path: NavigationPath
    @EnvironmentObject var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showLogin = false
    @State private var showSettings = false
    @State private var profile: Tieba_Profile_ProfileResponseData?
    @State private var profileUID: String?
    @State private var requestGeneration = RequestGeneration()

    private enum Destination: Hashable {
        case following(uid: Int64, isFollow: Bool)
        case forums, edit, service, about
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    if let account = appState.account {
                        profileHeader(account)
                    } else {
                        loginHeader
                    }
                }
                .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))

                if let account = appState.account {
                    let uid = Int64(account.uid) ?? 0
                    Section("我的内容") {
                        NavigationLink(value: AppRoute.userPosts(uid: uid, name: account.name, isThread: true)) {
                            rowLabel("我的发帖", icon: "doc.text", color: .blue)
                        }
                        NavigationLink(value: AppRoute.userPosts(uid: uid, name: account.name, isThread: false)) {
                            rowLabel("我的回帖", icon: "bubble.right", color: .teal)
                        }
                        NavigationLink(value: AppRoute.store) {
                            rowLabel("我的收藏", icon: "star", color: .orange)
                        }
                        NavigationLink(value: AppRoute.history) {
                            rowLabel("浏览历史", icon: "clock.arrow.circlepath", color: .purple)
                        }
                    }
                    Section("关注与资料") {
                        NavigationLink(value: Destination.forums) {
                            rowLabel("我的关注吧", icon: "square.grid.2x2", color: .indigo)
                        }
                        NavigationLink(value: Destination.following(uid: uid, isFollow: true)) {
                            rowLabel("关注列表", icon: "person.2", color: .blue)
                        }
                        NavigationLink(value: Destination.following(uid: uid, isFollow: false)) {
                            rowLabel("粉丝列表", icon: "person.2.wave.2", color: .pink)
                        }
                        NavigationLink(value: Destination.edit) {
                            rowLabel("修改资料", icon: "pencil.line", color: .teal)
                        }
                    }
                }

                Section {
                    Button { showSettings = true } label: {
                        rowLabel("设置", icon: "gearshape", color: .secondary)
                    }
                    .tint(.primary)
                    NavigationLink(value: Destination.service) {
                        rowLabel("服务中心", icon: "headphones", color: .green)
                    }
                    NavigationLink(value: Destination.about) {
                        rowLabel("关于", icon: "info.circle", color: .secondary)
                    }
                }

                if appState.isLoggedIn {
                    Section {
                        Button(role: .destructive) { appState.logout() } label: {
                            rowLabel("退出登录", icon: "rectangle.portrait.and.arrow.right", color: .red)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(CommunityDesign.background)
            .floatingScrollEdge([.top, .bottom])
            .navigationTitle("我的")
            .navigationBarTitleDisplayMode(.large)
            .modifier(NativeRootTabVisibility(isRoot: path.isEmpty))
            .navigationDestination(for: AppRoute.self) { RouteView(route: $0) }
            .navigationDestination(for: Destination.self) { destination in
                destinationView(destination)
                    .toolbar(.hidden, for: .tabBar)
            }
            .sheet(isPresented: $showLogin) { LoginView() }
            .sheet(isPresented: $showSettings) { ProfileSettingsSheet() }
            .refreshable { await loadProfile() }
            .task(id: appState.account?.uid) { await loadProfile() }
            .onChange(of: appState.account?.uid) { _, _ in path = NavigationPath() }
        }
    }

    private func profileHeader(_ account: Account) -> some View {
        let uid = Int64(account.uid) ?? 0
        let user = profileUID == account.uid ? profile?.user : nil
        return VStack(spacing: 20) {
            Button {
                path.append(AppRoute.user(uid: uid))
            } label: {
                HStack(spacing: 14) {
                    AvatarView(url: account.avatarURL, size: 64)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(account.name.isEmpty ? "贴吧用户" : account.name)
                            .font(.title3.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Text("UID：\(account.uid)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("查看个人主页")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 0) {
                Button {
                    path.append(Destination.following(uid: uid, isFollow: true))
                } label: { statItem("关注", user?.concernNum) }
                .frame(maxWidth: .infinity)
                Divider().frame(height: 28)
                Button {
                    path.append(Destination.following(uid: uid, isFollow: false))
                } label: { statItem("粉丝", user?.fansNum) }
                .frame(maxWidth: .infinity)
                Divider().frame(height: 28)
                Button {
                    path.append(AppRoute.userPosts(uid: uid, name: account.name, isThread: true))
                } label: { statItem("发帖", user?.postNum) }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
        }
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: profileUID)
    }

    private var loginHeader: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(.secondary)
            Text("发现你的贴吧")
                .font(.title3.weight(.bold))
            Button("登录百度账号") { showLogin = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            Text("登录后查看消息、收藏和关注。账号凭证仅保存在本机。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private func rowLabel(_ title: String, icon: String, color: Color) -> some View {
        CommunityIconLabel(title: title, systemImage: icon, tint: color)
    }

    private func statItem(_ title: String, _ value: Int32?) -> some View {
        VStack(spacing: 4) {
            Text(value.map { shortNum(Int64($0)) } ?? "—")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func destinationView(_ destination: Destination) -> some View {
        switch destination {
        case let .following(uid, isFollow): FollowListView(isFollow: isFollow, uid: uid)
        case .forums: MyForumsView()
        case .edit: EditProfilePage()
        case .service:
            WebViewPage(url: URL(string: "https://tieba.baidu.com/mo/q/service/pages/index")!)
        case .about: AboutView()
        }
    }

    private func loadProfile() async {
        let generation = requestGeneration.begin()
        guard let account = appState.account, let uid = Int64(account.uid), uid != 0 else {
            profile = nil
            profileUID = nil
            return
        }
        if profileUID != account.uid { profile = nil }
        let response = try? await TiebaEndpoints.userProfile(
            client: .shared, uid: uid, selfUid: uid, isSelf: true)
        guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account == account else { return }
        if let response {
            profile = response
            profileUID = account.uid
        }
    }
}

/// 我的关注吧（对齐 Android `UserLikeForumPage`：
/// `/c/f/forum/like` official 通道，page_no/page_size/uid；
/// 此前误用 /c/u/feed/userlikeforum + like_forum 解析 → 恒空）
@MainActor
struct MyForumsView: View {
    struct LikeForum: Identifiable {
        let id: String
        let name: String
        let levelId: String
        let avatar: String
    }

    @State private var forums: [LikeForum] = []
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        Group {
            if isLoading && forums.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, forums.isEmpty {
                UnavailableView(title: "加载失败", systemImage: "square.grid.2x2",
                                description: err,
                                retry: { Task { await load() } })
            } else if forums.isEmpty {
                UnavailableView(title: "暂无关注的吧", systemImage: "square.grid.2x2")
            } else {
                List(forums) { f in
                    NavigationLink {
                        ForumPage(forumName: f.name)
                    } label: {
                        HStack(spacing: 10) {
                            AvatarView(url: tiebaImageURL(f.avatar), size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).font(.subheadline.weight(.medium))
                                Text("\(f.levelId)级").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .refreshable { await load() }
            }
        }
        .navigationTitle("我的关注吧")
        .toolbar(.hidden, for: .tabBar)
        .task { if forums.isEmpty { await load() } }
    }

    private func load() async {
        guard let account = TiebaJSONClient.shared.accountProvider() else {
            errorText = "请先登录"
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await Self.fetchLikeForums(uid: nil)
            guard !Task.isCancelled, TiebaJSONClient.shared.accountProvider() == account else { return }
            forums = response
            errorText = nil
        } catch {
            guard !Task.isCancelled, TiebaJSONClient.shared.accountProvider() == account else { return }
            errorText = error.localizedDescription
            forums = []
        }
    }

    /// 拉取关注吧列表（uid=nil 查自己；uid=他人时走 friend_uid/is_guest，
    /// 对齐 Android MixedTiebaApiImpl.userLikeForumFlow:1566）
    static func fetchLikeForums(uid: Int64?) async throws -> [LikeForum] {
        guard let account = TiebaJSONClient.shared.accountProvider(),
              !account.uid.isEmpty else { throw TiebaAPIError.notLoggedIn }
        let myUid = Int64(account.uid) ?? 0
        let isSelf = uid == nil || uid == myUid
        var params = ["page_no": "1", "page_size": "50", "uid": account.uid]
        if !isSelf, let uid {
            params["friend_uid"] = "\(uid)"
            params["is_guest"] = "1"
        }
        let data = try await TiebaJSONClient.shared.post(
            path: "/c/f/forum/like", params: params,
            channel: .official, forceLogin: true)
        struct Resp: Decodable {
            struct ForumList: Decodable {
                let forumList: [Forum]?
                /// 服务端键名 "non-gconforum"（含连字符，自定义 CodingKeys）
                let nonGconforum: [Forum]?
                enum CodingKeys: String, CodingKey {
                    case forumList = "forum_list"
                    case nonGconforum = "non-gconforum"
                }
            }
            struct Forum: Decodable {
                let id: FlexibleString?
                let name: String?
                let level_id: FlexibleString?
                let avatar: String?
            }
            let error_code: FlexibleString?
            let error: ForumError?
            let forum_list: ForumList?
            let common_forum_list: ForumList?
            struct ForumError: Decodable {
                let errno: FlexibleString?
                let errmsg: String?
            }
        }
        let resp = try TiebaJSONClient.decode(Resp.self, from: data)
        if let code = resp.error_code?.value, code != "0" {
            throw TiebaAPIError.apiError(code: Int(code) ?? -1,
                                         message: resp.error?.errmsg ?? "获取关注吧失败")
        }
        var list: [LikeForum] = []
        let seen = NSMutableSet()
        for f in (resp.forum_list?.nonGconforum ?? [])
            + (resp.forum_list?.forumList ?? [])
            + (resp.common_forum_list?.nonGconforum ?? []) {
            let id = f.id?.value ?? ""
            guard !id.isEmpty, !seen.contains(id) else { continue }
            seen.add(id)
            list.append(LikeForum(id: id, name: f.name ?? "",
                                  levelId: f.level_id?.value ?? "0",
                                  avatar: f.avatar ?? ""))
        }
        return list
    }
}

private struct ProfileSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SettingsView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark")
                                .foregroundStyle(.primary)
                        }
                        .tint(.primary)
                        .accessibilityLabel("关闭设置")
                    }
                }
        }
    }
}
