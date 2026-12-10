import SwiftUI
import Observation

/// 发现页：导航栏分段切换推荐 / 关注动态；UID 查人统一放入搜索。
/// toolbar 右上角放大镜 → 全局搜索（Android 顶部 search icon）。
@MainActor
struct ExploreView: View {
    @State private var subTab: SubTab = .recommend
    @State private var showOpenLink = false
    @State private var recommended = RecommendFeedState()
    @State private var following = ConcernFeedState()
    @Environment(\.openTiebaRoute) private var openRoute
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    enum SubTab: String, CaseIterable, Hashable {
        case recommend = "推荐"
        case concern = "关注动态"
    }

    var body: some View {
            Group {
                switch subTab {
                case .recommend: RecommendFeedView(state: recommended)
                case .concern: ConcernFeedView(state: following)
                }
            }
            .background(CommunityDesign.readingBackground)
            .navigationTitle(horizontalSizeClass == .regular ? "" : "发现")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: horizontalSizeClass == .regular ? .topBarLeading : .principal) {
                    Picker("频道", selection: Binding(get: { subTab }, set: { value in
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { subTab = value }
                    })) {
                        ForEach(SubTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 184)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        openRoute(.search)
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .accessibilityLabel("搜索")
                    Menu {
                        Toggle("吧名层级显示", isOn: Binding(
                            get: { AppPreferences.shared.showFeedForumNameHierarchy },
                            set: { AppPreferences.shared.showFeedForumNameHierarchy = $0 }
                        ))
                        .accessibilityIdentifier("feed.forumNameHierarchy")
                        Divider()
                        if horizontalSizeClass == .regular {
                            RegularColumnMenu()
                            Divider()
                        }
                        Button { showOpenLink = true } label: {
                            Label("打开链接或帖号", systemImage: "link")
                        }
                        Button { openRoute(.hot) } label: {
                            Label("热榜", systemImage: "flame")
                        }
                        Button { openRoute(.topicList) } label: {
                            Label("热议话题", systemImage: "flame.fill")
                        }
                        Button { openRoute(.store) } label: {
                            Label("我的收藏", systemImage: "star")
                        }
                        Button { openRoute(.history) } label: {
                            Label("浏览历史", systemImage: "clock.arrow.circlepath")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .accessibilityLabel("首页选项")
                }
            }
            .sheet(isPresented: $showOpenLink) { OpenLinkSheet(onOpen: openRoute) }
    }
}

// MARK: - 推荐流（原 ExploreView 的个性化推荐，Android PersonalizedPage）

@MainActor
@Observable
final class RecommendFeedState {
    var threads: [Tieba_ThreadInfo] = []
    var dislikeResources: [Int64: [Tieba_DislikeReason]] = [:]
    var followedForumIds: Set<Int64>?
    var followedUID: String?
    var followError: String?
    var paginationError: String?
    var isLoading = false
    var isLoadingMore = false
    var pageCursor = SequentialPageCursor()
    var requestGeneration = RequestGeneration()
    var hasMore = true
    var hasLoaded = false
    var needsRevalidation = true
    var loadedUID: String?
    var errorText: String?
    var refreshFeedback: String?

    func apply(_ data: Tieba_PersonalizedResponseData, refresh: Bool,
               requestedPage: Int, reportsNewCount: Bool) {
        let previousIDs = Set(threads.map(\.tid))
        let list = data.threadList.filter { !$0.isLive }
        if refresh { dislikeResources = [:] }
        for personalized in data.threadPersonalized where !personalized.dislikeResource.isEmpty {
            dislikeResources[Int64(bitPattern: personalized.tid)] = personalized.dislikeResource
        }
        var seen = refresh ? Set<Int64>() : previousIDs
        let unique = list.filter { seen.insert($0.tid).inserted }
        threads = refresh ? unique : threads + unique
        pageCursor.commit(page: requestedPage)
        hasMore = !data.threadList.isEmpty && !unique.isEmpty
        errorText = nil
        hasLoaded = true
        if refresh {
            let newCount = unique.filter { !previousIDs.contains($0.tid) }.count
            refreshFeedback = reportsNewCount
                ? (newCount == 0 ? "推荐已是最新" : "已更新，新增 \(newCount) 条推荐") : nil
        }
    }
}

@MainActor
private struct RecommendFeedView: View {
    @State var state = RecommendFeedState()
    @Environment(AppState.self) private var appState
    /// 不感兴趣理由（tid → dislikeResource，Android ThreadPersonalized 1:1）
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RootTabScrollView(tab: 0, isRefreshing: state.isLoading,
                          onRefresh: { await refreshFeed() }) {
            LazyVStack(spacing: 0) {
                if state.isLoading && state.threads.isEmpty {
                    ProgressView().padding(40)
                } else if let error = state.errorText, state.threads.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark",
                                    description: error, retry: { Task { await load(refresh: true) } })
                }
                if let error = state.errorText, !state.threads.isEmpty {
                    Text("刷新失败：\(error)")
                        .font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(10)
                }
                if let error = state.followError {
                    Button(error) { Task { await loadFollowedForums() } }
                        .font(.footnote).padding(12)
                }
                ThreadListView(threads: visibleThreads,
                               dislikeProvider: { state.dislikeResources[$0] ?? [] },
                               onDislike: { thread in
                                   state.threads.removeAll { $0.tid == thread.tid }
                                   state.dislikeResources[thread.tid] = nil
                               })
                if state.hasLoaded && state.threads.isEmpty && !state.isLoading && state.errorText == nil {
                    UnavailableView(title: "暂无推荐", systemImage: "text.bubble",
                                    description: "下拉刷新再试试")
                }
                if let error = state.paginationError {
                    Button("加载更多失败，点击重试") { Task { await loadMore() } }
                        .padding().accessibilityHint(error)
                } else if state.hasMore && !state.isLoading && !state.threads.isEmpty && canShowFilteredFeed {
                    LoadMoreFooter { await loadMore() }.id(state.pageCursor.page)
                }
            }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await refreshFeed() }
        .rootTabScrollEdge()
        .background(CommunityDesign.readingBackground)
        .overlay(alignment: .top) {
            if let feedback = state.refreshFeedback {
                Text(feedback)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .glassSurface(in: Capsule())
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.updatesFrequently)
                    .transition(.opacity)
            }
        }
        .task(id: state.refreshFeedback) {
            guard state.refreshFeedback != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { state.refreshFeedback = nil }
        }
        .task(id: appState.account?.uid) {
            let uid = appState.account?.uid ?? ""
            if state.loadedUID != uid {
                _ = state.requestGeneration.begin()
                state.loadedUID = uid
                state.hasLoaded = false
                state.needsRevalidation = true
                state.threads = []
                state.dislikeResources = [:]
                state.pageCursor = SequentialPageCursor()
                state.errorText = nil
                state.paginationError = nil
                state.isLoading = false
                state.isLoadingMore = false
                state.hasMore = true
                state.refreshFeedback = nil
            }
            // A cancelled initial task must not mark an empty feed as loaded.
            if !state.hasLoaded || state.needsRevalidation {
                let generation = state.requestGeneration.value
                let cache = TabSnapshotStore.shared
                var cached = cache.cachedRecommendation(uid: uid)
                if cached == nil { cached = await cache.restoreRecommendation(uid: uid) }
                guard !Task.isCancelled, state.requestGeneration.isCurrent(generation),
                      (appState.account?.uid ?? "") == uid else { return }
                if let cached {
                    state.apply(cached, refresh: true, requestedPage: 1, reportsNewCount: false)
                }
                await load(refresh: true)
            }
        }
        .task(id: prefs.showFollowedOnly ? (appState.account?.uid ?? "") : nil) {
            if prefs.showFollowedOnly {
                if state.followedUID != appState.account?.uid || state.followedForumIds == nil {
                    await loadFollowedForums()
                }
            } else {
                state.followedForumIds = nil
                state.followedUID = nil
                state.followError = nil
            }
        }
    }

    private var canShowFilteredFeed: Bool {
        !prefs.showFollowedOnly ||
            (state.followedUID == appState.account?.uid && state.followedForumIds?.isEmpty == false)
    }

    private func refreshFeed() async {
        // Keep a refresh alive when SwiftUI ends the refresh-control task.
        // Account and generation guards continue to reject stale responses.
        await Task { @MainActor in
            await load(refresh: true, reportsNewCount: true)
            if prefs.showFollowedOnly { await loadFollowedForums() }
        }.value
    }

    /// 只推荐已关注的吧开关生效的可见列表
    private var visibleThreads: [Tieba_ThreadInfo] {
        guard state.loadedUID == (appState.account?.uid ?? "") else { return [] }
        guard prefs.showFollowedOnly else { return state.threads }
        guard state.followedUID == appState.account?.uid, let ids = state.followedForumIds else { return [] }
        return state.threads.filter { ids.contains($0.forumID) }
    }

    /// 使用进吧接口的实际关注列表，浏览过的吧不代表关注关系。
    private func loadFollowedForums() async {
        guard let uid = appState.account?.uid else {
            state.followError = "登录后可查看已关注吧的推荐"
            return
        }
        do {
            let forums = try await TabSnapshotStore.shared.refreshForums(uid: uid)
            guard !Task.isCancelled, prefs.showFollowedOnly, appState.account?.uid == uid else { return }
            state.followedForumIds = Set(forums.likeForums.map(\.forumID))
            state.followedUID = uid
            state.followError = state.followedForumIds?.isEmpty == true ? "暂无已关注的吧" : nil
        } catch {
            guard !Task.isCancelled, prefs.showFollowedOnly, appState.account?.uid == uid else { return }
            state.followError = "关注吧加载失败，点击重试"
        }
    }

    private func load(refresh: Bool, reportsNewCount: Bool = false) async {
        guard !Task.isCancelled else { return }
        if !refresh && (state.isLoading || state.isLoadingMore) { return }
        let generation = state.requestGeneration.begin()
        let uid = appState.account?.uid
        state.paginationError = nil
        if refresh { state.refreshFeedback = nil }
        if refresh {
            state.isLoading = true
        } else {
            state.isLoadingMore = true
        }
        defer {
            if state.requestGeneration.isCurrent(generation) {
                state.isLoading = false
                state.isLoadingMore = false
            }
        }
        let requestedPage = state.pageCursor.requestedPage(refresh: refresh)
        do {
            let data = try await TiebaEndpoints.personalized(
                client: .shared, loadType: refresh ? 1 : 2, page: requestedPage)
            guard !Task.isCancelled, state.requestGeneration.isCurrent(generation), appState.account?.uid == uid else { return }
            state.apply(data, refresh: refresh, requestedPage: requestedPage, reportsNewCount: reportsNewCount)
            state.needsRevalidation = false
            if refresh {
                await TabSnapshotStore.shared.saveRecommendation(data, uid: uid ?? "")
            }
        } catch {
            guard !Task.isCancelled, state.requestGeneration.isCurrent(generation), appState.account?.uid == uid else { return }
            if refresh { state.errorText = error.localizedDescription }
            else { state.paginationError = error.localizedDescription }
        }
    }

    private func loadMore() async {
        guard !state.isLoading, !state.isLoadingMore, state.hasMore else { return }
        await load(refresh: false)
    }
}

// MARK: - 关注动态（内嵌，Android ConcernPage）

@MainActor
@Observable
final class ConcernFeedState {
    var hasLoaded = false
    var threads: [Tieba_ThreadInfo] = []
    var pageTag = ""
    var isLoading = false
    var isLoadingMore = false
    var errorText: String?
    var paginationFailed = false
    var requestGeneration = RequestGeneration()
    var displayedUID: String?
}

@MainActor
struct ConcernFeedView: View {
    @State var state = ConcernFeedState()
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var uid: String? { appState.isLoggedIn ? appState.account?.uid : nil }

    var body: some View {
        RootTabScrollView(tab: 0, isRefreshing: state.isLoading,
                          onRefresh: { await load() }) {
            LazyVStack(spacing: 0) {
                if uid == nil {
                    UnavailableView(title: "未登录", systemImage: "person.2",
                                    description: "登录后可查看关注动态")
                } else if state.displayedUID != uid || (state.isLoading && state.threads.isEmpty) {
                    ProgressView().padding(40)
                } else if let error = state.errorText, state.threads.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "person.2",
                                    description: error, retry: { Task { await load() } })
                } else {
                    if let error = state.errorText {
                        Text("刷新失败：\(error)")
                            .font(.footnote).foregroundStyle(.secondary).padding(12)
                    }
                    ThreadListView(threads: state.threads)
                    if state.threads.isEmpty, state.pageTag.isEmpty {
                        UnavailableView(title: "暂无关注动态", systemImage: "person.2")
                    }
                    if !state.isLoading, state.paginationFailed {
                        Button("加载下一页失败，重试") { Task { await loadMore() } }
                            .font(.footnote).padding(16).disabled(state.isLoadingMore)
                    } else if !state.isLoading, !state.pageTag.isEmpty {
                        LoadMoreFooter { await loadMore() }.id(state.pageTag)
                    }
                }
            }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .refreshable { await load() }
        .rootTabScrollEdge()
        .background(CommunityDesign.readingBackground)
        .task(id: uid) {
            guard state.displayedUID != uid || !state.hasLoaded else { return }
            await load()
        }
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        let generation = state.requestGeneration.begin()
        let requestedUID = uid
        if state.displayedUID != requestedUID {
            state.threads = []
            state.pageTag = ""
            state.errorText = nil
            state.paginationFailed = false
            state.displayedUID = requestedUID
            state.hasLoaded = false
        }
        state.isLoadingMore = false
        guard let requestedUID else {
            state.isLoading = false
            return
        }
        state.isLoading = true
        defer {
            if state.requestGeneration.isCurrent(generation) { state.isLoading = false }
        }
        do {
            let data = try await TiebaExtraEndpoints.userLike(client: .shared, loadType: 1)
            guard canCommit(uid: requestedUID, generation: generation) else { return }
            state.threads = uniqueItems(data.threadInfo.map(\.threadList), existingIDs: [], id: \.tid)
            state.pageTag = data.pageTag
            state.paginationFailed = false
            state.errorText = nil
            state.hasLoaded = true
        } catch {
            guard canCommit(uid: requestedUID, generation: generation) else { return }
            state.errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !Task.isCancelled, !state.isLoading, !state.isLoadingMore, !state.pageTag.isEmpty,
              let uid, uid == state.displayedUID else { return }
        let requestedTag = state.pageTag
        let generation = state.requestGeneration.begin()
        state.isLoadingMore = true
        defer {
            if state.requestGeneration.isCurrent(generation) { state.isLoadingMore = false }
        }
        do {
            let data = try await TiebaExtraEndpoints.userLike(client: .shared,
                                                              pageTag: requestedTag, loadType: 2)
            guard canCommit(uid: uid, generation: generation) else { return }
            state.threads += uniqueItems(data.threadInfo.map(\.threadList), existingIDs: Set(state.threads.map(\.tid)), id: \.tid)
            state.pageTag = data.pageTag == requestedTag ? "" : data.pageTag
            state.paginationFailed = false
        } catch {
            guard canCommit(uid: uid, generation: generation) else { return }
            state.paginationFailed = true
        }
    }

    private func canCommit(uid: String, generation: UInt64) -> Bool {
        !Task.isCancelled && state.requestGeneration.isCurrent(generation) && self.uid == uid
    }
}

// MARK: - 统一路由分发（避免每个页面重复 navigationDestination）

struct RouteView: View {
    let route: AppRoute

    var body: some View {
        Group {
        switch route {
        case .forum(let name, let preview):
            ForumPage(forumName: name, preview: preview)
        case .thread(let id, let title, let forumId, let onlyLz, let desc, let preview):
            ThreadPage(threadID: id, title: title, forumId: forumId,
                       initialOnlyLz: onlyLz, initialSortDesc: desc, preview: preview)
        case .user(let uid, let preview):
            UserProfilePage(uid: uid, preview: preview)
        case .hot:
            HotPage()
        case .concern:
            ConcernPage()
        case .homeFeed:
            HomeFeedPage()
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
            NativePhotoViewer(initialItems: items, initialIndex: index)
                .toolbar(.hidden, for: .navigationBar)
        case .search:
            SearchPage()
        case .forumSearch(let name):
            ForumSearchPostPage(forumName: name)
        case .settings:
            SettingsView()
        case .settingsPage(let page):
            SettingsDestination(route: page)
        case .following(let uid, let isFollow):
            FollowListView(isFollow: isFollow, uid: uid)
        case .userForums(let uid):
            UserLikeForumListPage(uid: uid)
        case .myForums:
            MyForumsView()
        case .editProfile:
            EditProfilePage()
        case .forumRule(let id):
            ForumRulePage(forumId: id)
        case .forumTab(let id, let name, let tab):
            GeneralTabListPage(forumId: id, forumName: name, tab: tab)
        case .floor(let threadId, let postId, let forumId, let name, let floor):
            FloorDetailPage(threadId: threadId, postId: postId, forumId: forumId,
                            forumName: name, title: floor > 0 ? "\(floor)楼的回复" : "楼中楼")
        }
        }
    }
}
