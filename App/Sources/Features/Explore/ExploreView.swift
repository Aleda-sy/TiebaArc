import SwiftUI

/// 发现页（对应 Android `ExplorePage`）：子 Tab 个性化推荐 / 关注动态 / 找人；
/// toolbar 右上角放大镜 → 全局搜索（Android 顶部 search icon）。
@MainActor
struct ExploreView: View {
    @State private var subTab: SubTab = .recommend
    @Binding var path: NavigationPath
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum SubTab: String, CaseIterable, Hashable {
        case recommend = "推荐"
        case concern = "关注动态"
        case findUser = "找人"
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("频道", selection: Binding(get: { subTab }, set: { tab in
                    withAnimation(CommunityDesign.animation(reduceMotion: reduceMotion)) { subTab = tab }
                })) {
                    ForEach(SubTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, CommunityDesign.horizontalInset)
                .padding(.vertical, 10)

                TabView(selection: $subTab) {
                    RecommendFeedView().tag(SubTab.recommend)
                    ConcernFeedView().tag(SubTab.concern)
                    FindUserView().tag(SubTab.findUser)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .background(CommunityDesign.background)
            .navigationTitle("发现")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        path.append(AppRoute.search)
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    Menu {
                        Button { path.append(AppRoute.hot) } label: {
                            Label("热榜", systemImage: "flame")
                        }
                        Button { path.append(AppRoute.topicList) } label: {
                            Label("热议话题", systemImage: "flame.fill")
                        }
                        Button { path.append(AppRoute.store) } label: {
                            Label("我的收藏", systemImage: "star")
                        }
                        Button { path.append(AppRoute.history) } label: {
                            Label("浏览历史", systemImage: "clock.arrow.circlepath")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .navigationDestination(for: AppRoute.self) { route in
                RouteView(route: route)
            }
        }
    }
}

// MARK: - 推荐流（原 ExploreView 的个性化推荐，Android PersonalizedPage）

@MainActor
private struct RecommendFeedView: View {
    @EnvironmentObject private var appState: AppState
    @State private var threads: [Tieba_ThreadInfo] = []
    /// 不感兴趣理由（tid → dislikeResource，Android ThreadPersonalized 1:1）
    @State private var dislikeResources: [Int64: [Tieba_DislikeReason]] = [:]
    @State private var followedForumIds: Set<Int64>?
    @State private var followedUID: String?
    @State private var followError: String?
    @State private var paginationError: String?
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var pageCursor = SequentialPageCursor()
    @State private var requestGeneration = RequestGeneration()
    @State private var hasMore = true
    @State private var loadedUID: String?
    @State private var errorText: String?
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if isLoading && threads.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, threads.isEmpty {
                UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark",
                                description: err, retry: { Task { await load(refresh: true) } })
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if let err = errorText, !threads.isEmpty {
                            // 刷新失败但已有内容：顶部横条提示（下次刷新成功自动消失）
                            Text("刷新失败：\(err)")
                                .font(.caption).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(6)
                                .background(CommunityDesign.subtleFill)
                        }
                        if let followError {
                            Button(followError) { Task { await loadFollowedForums() } }
                                .font(.footnote)
                        }
                        ThreadListView(threads: visibleThreads,
                                       dislikeProvider: { tid in
                                           dislikeResources[tid] ?? []
                                       },
                                       onDislike: { t in
                                           threads.removeAll { $0.tid == t.tid }
                                           dislikeResources[t.tid] = nil
                                       })
                        if let paginationError {
                            Button("加载更多失败，点击重试") { Task { await loadMore() } }
                                .padding()
                                .accessibilityHint(paginationError)
                        } else if hasMore && !isLoading && !threads.isEmpty && canShowFilteredFeed {
                            LoadMoreFooter { await loadMore() }
                                .id(pageCursor.page)
                        }
                    }
                }
                .refreshable {
                    if prefs.showFollowedOnly { await loadFollowedForums() }
                    await load(refresh: true)
                }
                .floatingScrollEdge(.vertical)
            }
        }
        .background(CommunityDesign.background)
        .animation(CommunityDesign.animation(reduceMotion: reduceMotion), value: isLoading && threads.isEmpty)
        .task(id: appState.account?.uid) {
            let uid = appState.account?.uid ?? ""
            guard loadedUID != uid else { return }
            loadedUID = uid
            _ = requestGeneration.begin()
            threads = []
            dislikeResources = [:]
            pageCursor = SequentialPageCursor()
            await load(refresh: true)
        }
        .task(id: prefs.showFollowedOnly ? (appState.account?.uid ?? "") : nil) {
            followedForumIds = nil
            followedUID = nil
            followError = nil
            if prefs.showFollowedOnly { await loadFollowedForums() }
        }
    }

    private var canShowFilteredFeed: Bool {
        !prefs.showFollowedOnly ||
            (followedUID == appState.account?.uid && followedForumIds?.isEmpty == false)
    }

    /// 只推荐已关注的吧开关生效的可见列表
    private var visibleThreads: [Tieba_ThreadInfo] {
        guard prefs.showFollowedOnly else { return threads }
        guard followedUID == appState.account?.uid, let followedForumIds else { return [] }
        return threads.filter { followedForumIds.contains($0.forumID) }
    }

    /// 使用进吧接口的实际关注列表，浏览过的吧不代表关注关系。
    private func loadFollowedForums() async {
        guard let uid = appState.account?.uid else {
            followError = "登录后可查看已关注吧的推荐"
            return
        }
        do {
            let forums = try await TiebaExtraEndpoints.forumRecommend(client: .shared)
            guard !Task.isCancelled, prefs.showFollowedOnly, appState.account?.uid == uid else { return }
            followedForumIds = Set(forums.likeForum.map(\.forumID))
            followedUID = uid
            followError = followedForumIds?.isEmpty == true ? "暂无已关注的吧" : nil
        } catch {
            guard !Task.isCancelled, prefs.showFollowedOnly, appState.account?.uid == uid else { return }
            followError = "关注吧加载失败，点击重试"
        }
    }

    private func load(refresh: Bool) async {
        if !refresh && (isLoading || isLoadingMore) { return }
        let generation = requestGeneration.begin()
        let uid = appState.account?.uid
        paginationError = nil
        if refresh {
            isLoading = true
        } else {
            isLoadingMore = true
        }
        defer {
            if requestGeneration.isCurrent(generation) {
                isLoading = false
                isLoadingMore = false
            }
        }
        let requestedPage = pageCursor.requestedPage(refresh: refresh)
        do {
            let data = try await TiebaEndpoints.personalized(
                client: .shared, loadType: refresh ? 1 : 2, page: requestedPage)
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account?.uid == uid else { return }
            let list = data.threadList.filter { !$0.isLive } // 过滤直播帖（对齐 Android）
            // 不感兴趣理由（Android threadPersonalized join by tid）
            if refresh { dislikeResources = [:] }
            for p in data.threadPersonalized where !p.dislikeResource.isEmpty {
                dislikeResources[Int64(bitPattern: p.tid)] = p.dislikeResource
            }
            var seen = Set(refresh ? [] : threads.map(\.tid))
            let unique = list.filter { seen.insert($0.tid).inserted }
            threads = refresh ? unique : threads + unique
            pageCursor.commit(page: requestedPage)
            hasMore = !data.threadList.isEmpty && !unique.isEmpty
            errorText = nil
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account?.uid == uid else { return }
            if refresh { errorText = error.localizedDescription }
            else { paginationError = error.localizedDescription }
        }
    }

    private func loadMore() async {
        guard !isLoading, !isLoadingMore, hasMore else { return }
        await load(refresh: false)
    }
}

// MARK: - 关注动态（内嵌，Android ConcernPage）

@MainActor
struct ConcernFeedView: View {
    @EnvironmentObject private var appState: AppState
    @State private var threads: [Tieba_ThreadInfo] = []
    @State private var pageTag = ""
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var paginationFailed = false
    @State private var requestGeneration = RequestGeneration()
    @State private var displayedUID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var uid: String? { appState.isLoggedIn ? appState.account?.uid : nil }

    var body: some View {
        Group {
            if uid == nil {
                UnavailableView(title: "未登录", systemImage: "person.2", description: "登录后可查看关注动态")
            } else if displayedUID != uid || (isLoading && threads.isEmpty) {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, threads.isEmpty {
                UnavailableView(title: "加载失败", systemImage: "person.2",
                                description: err, retry: { Task { await load() } })
            } else {
                feed
            }
        }
        .background(CommunityDesign.background)
        .animation(CommunityDesign.animation(reduceMotion: reduceMotion), value: isLoading && threads.isEmpty)
        .task(id: uid) {
            guard displayedUID != uid || threads.isEmpty else { return }
            await load()
        }
    }

    private var feed: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let errorText, !threads.isEmpty {
                    Text("刷新失败：\(errorText)")
                        .font(.footnote).foregroundStyle(.secondary)
                        .padding(12)
                }
                ThreadListView(threads: threads)
                if threads.isEmpty, pageTag.isEmpty {
                    UnavailableView(title: "暂无关注动态", systemImage: "person.2")
                }
                if !isLoading, paginationFailed {
                    Button("加载下一页失败，重试") { Task { await loadMore() } }
                        .font(.footnote)
                        .padding(16)
                        .disabled(isLoadingMore)
                } else if !isLoading, !pageTag.isEmpty {
                    LoadMoreFooter { await loadMore() }.id(pageTag)
                }
            }
        }
        .refreshable { await load() }
        .floatingScrollEdge(.vertical)
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        let requestedUID = uid
        if displayedUID != requestedUID {
            threads = []
            pageTag = ""
            errorText = nil
            paginationFailed = false
            displayedUID = requestedUID
        }
        isLoadingMore = false
        guard let requestedUID else {
            isLoading = false
            return
        }
        isLoading = true
        defer {
            if requestGeneration.isCurrent(generation) { isLoading = false }
        }
        do {
            let data = try await TiebaExtraEndpoints.userLike(client: .shared, loadType: 1)
            guard canCommit(uid: requestedUID, generation: generation) else { return }
            threads = uniqueItems(data.threadInfo.map(\.threadList), existingIDs: [], id: \.tid)
            pageTag = data.pageTag
            paginationFailed = false
            errorText = nil
        } catch {
            guard canCommit(uid: requestedUID, generation: generation) else { return }
            errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !Task.isCancelled, !isLoading, !isLoadingMore, !pageTag.isEmpty,
              let uid, uid == displayedUID else { return }
        let requestedTag = pageTag
        let generation = requestGeneration.begin()
        isLoadingMore = true
        defer {
            if requestGeneration.isCurrent(generation) { isLoadingMore = false }
        }
        do {
            let data = try await TiebaExtraEndpoints.userLike(client: .shared,
                                                              pageTag: requestedTag, loadType: 2)
            guard canCommit(uid: uid, generation: generation) else { return }
            threads += uniqueItems(data.threadInfo.map(\.threadList), existingIDs: Set(threads.map(\.tid)), id: \.tid)
            pageTag = data.pageTag == requestedTag ? "" : data.pageTag
            paginationFailed = false
        } catch {
            guard canCommit(uid: uid, generation: generation) else { return }
            paginationFailed = true
        }
    }

    private func canCommit(uid: String, generation: UInt64) -> Bool {
        !Task.isCancelled && requestGeneration.isCurrent(generation) && self.uid == uid
    }
}

// MARK: - 找人（Android SearchUserTabPage：UID 直达个人主页）

@MainActor
private struct FindUserView: View {
    @State private var input = ""
    @State private var searching = false
    @State private var result: Tieba_Profile_ProfileResponseData?
    @State private var errorText: String?

    var body: some View {
        Form {
            Section("通过 UID 找人") {
                TextField("输入用户 UID（纯数字）", text: $input)
                    .keyboardType(.numberPad)
                Button {
                    Task { await search() }
                } label: {
                    if searching {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("查找").frame(maxWidth: .infinity)
                    }
                }
                .disabled(Int64(input) == nil || searching)
            }
            if let err = errorText {
                Section { Text(err).font(.footnote).foregroundStyle(.secondary) }
            }
            if let r = result {
                Section("结果") {
                    NavigationLink(value: AppRoute.user(uid: uid)) {
                        HStack(spacing: 12) {
                            AvatarView(url: Tieba_ThreadInfo.portraitURL(r.user.portrait), size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.user.nameShow.isEmpty ? r.user.name : r.user.nameShow)
                                    .font(.subheadline.weight(.medium))
                                if !r.user.intro.isEmpty {
                                    Text(r.user.intro).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var uid: Int64 { Int64(input) ?? 0 }

    private func search() async {
        searching = true
        result = nil
        errorText = nil
        defer { searching = false }
        do {
            result = try await TiebaEndpoints.userProfile(
                client: .shared, uid: uid, selfUid: 0, isSelf: false)
        } catch {
            errorText = "未找到该用户：\(error.localizedDescription)"
        }
    }
}

// MARK: - 统一路由分发（避免每个页面重复 navigationDestination）

struct RouteView: View {
    let route: AppRoute

    var body: some View {
        Group {
        switch route {
        case .forum(let name):
            ForumPage(forumName: name)
        case .thread(let id, let title, let forumId, let onlyLz, let desc):
            ThreadPage(threadID: id, title: title, forumId: forumId,
                       initialOnlyLz: onlyLz, initialSortDesc: desc)
        case .user(let uid):
            UserProfilePage(uid: uid)
        case .hot:
            HotPage()
        case .concern:
            ConcernPage()
        case .homeFeed:
            HomeFeedPage(ownsNavigationStack: false)
        case .store:
            ThreadStorePage()
        case .history:
            HistoryPageView()
        case .userPosts(let uid, let name, let isThread):
            UserPostListPage(uid: uid, name: name, isThread: isThread)
        case .topicList:
            TopicListPage()
        case .topicDetail(let id, let name):
            TopicDetailPage(topicId: id, topicName: name)
        case .forumDetail(let id, let name):
            ForumDetailPage(forumId: id, forumName: name)
        case .analysis(let uid, let name):
            PostAnalysisPage(uid: uid, name: name)
        case .photoView(let items, let index):
            SKPhotoBrowserHost(initialItems: items, initialIndex: index)
        case .search:
            SearchPage()
        case .forumSearch(let name):
            ForumSearchPostPage(forumName: name)
        }
        }
        .toolbar(.hidden, for: .tabBar)
    }
}
