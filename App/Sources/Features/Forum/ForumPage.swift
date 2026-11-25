import SwiftUI
import UIKit

/// 吧页（对应 Android `ForumPage`）：吧信息 + 帖子列表（最新/精华）+ 签到
@MainActor
struct ForumPage: View {
    let forumName: String

    @EnvironmentObject private var appState: AppState
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var forum: Tieba_FrsPage_ForumInfo?
    @State private var threads: [Tieba_ThreadInfo] = []
    @State private var tab: ForumTab = .latest
    @State private var latestSort = 0          // 0=回复时间 1=发帖时间（Android ForumSortType）
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var paginationError: String?
    @State private var cursor = QueryPageCursor<Query>()
    @State private var requestGeneration = RequestGeneration()
    @State private var signStatus: String?
    @State private var isSigning = false
    /// 签到结果弹窗（对齐 Android ForumViewModel:100-112 经验/排名/连续天数）
    @State private var signResult: ForumSignResponse.UserInfo?
    @State private var showSignResult = false
    /// 关注确认取关弹窗
    @State private var showUnfollowConfirm = false
    @State private var isTogglingLike = false
    @State private var scrollToTop = 0
    @State private var toast: String?
    @State private var showNewPost = false
    @State private var forumDetailRoute = false
    @State private var generalTabRoute: GeneralTabListPage.TabInfo?
    @State private var generalTabs: [Tieba_FrsTabInfo] = []

    enum ForumTab: Hashable { case latest, good }

    private struct Query: Hashable {
        let tab: ForumTab
        let sort: Int

        var isGood: Bool { tab == .good }
    }

    private var query: Query {
        Query(tab: tab, sort: tab == .latest ? latestSort : 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            // 层级顺序对齐 Android ForumPage.kt：吧信息头在上（840 行），Tab 行在下（872 行）
            forumHeader
            Picker("排序", selection: $tab) {
                Text("最新").tag(ForumTab.latest)
                Text("精华").tag(ForumTab.good)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            content
        }
        .navigationTitle(forumName)
        .navigationBarTitleDisplayMode(.inline)
        .bottomBarHidden()
        .navigationDestination(for: AppRoute.self) { RouteView(route: $0) }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                // 吧内搜索（Android ForumSearchPostPage）
                NavigationLink(value: AppRoute.forumSearch(name: forumName)) {
                    Image(systemName: "magnifyingglass")
                }
                if canPost {
                    Button {
                        showNewPost = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
                Menu {
                    if tab == .latest {
                        // Android 最新 tab 子菜单：按回复时间/按发帖时间排序
                        Picker("排序方式", selection: $latestSort) {
                            Text("按回复时间").tag(0)
                            Text("按发帖时间").tag(1)
                        }
                    }
                    if forum != nil {
                        Button {
                            forumDetailRoute = true
                        } label: {
                            Label("吧详情", systemImage: "info.circle")
                        }
                    }
                    if !generalTabs.isEmpty {
                        Menu {
                            ForEach(generalTabs, id: \.tabID) { t in
                                Button {
                                    generalTabRoute = GeneralTabListPage.TabInfo(id: t.tabID,
                                                                                 name: t.tabName,
                                                                                 type: t.tabType)
                                } label: {
                                    Text(t.tabName)
                                }
                            }
                        } label: {
                            Label("通用标签", systemImage: "list.bullet")
                        }
                    }
                    Button {
                        UIPasteboard.general.string = "https://tieba.baidu.com/f?kw=\(forumName)"
                        toast = "链接已复制"
                    } label: {
                        Label("复制链接", systemImage: "link")
                    }
                    ShareLink(item: URL(string: "https://tieba.baidu.com/f?kw=\(forumName)")!) {
                        Label("分享", systemImage: "square.and.arrow.up")
                    }
                    // 取关（Android ForumPage.kt:655-663 菜单项，带确认弹窗）
                    if appState.isLoggedIn, forum?.isLike == 1 {
                        Divider()
                        Button(role: .destructive) {
                            showUnfollowConfirm = true
                        } label: {
                            Label("取消关注本吧", systemImage: "person.minus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .alert("签到成功", isPresented: $showSignResult) {
            Button("好的", role: .cancel) {}
        } message: {
            if let info = signResult {
                Text("""
                经验值 +\(info.sign_bonus_point?.value ?? 8)
                连续签到 \(info.cont_sign_num?.value ?? 1) 天
                本吧排名 第\(info.user_sign_rank?.value ?? 0) 名
                """)
            }
        }
        .alert("取消关注", isPresented: $showUnfollowConfirm) {
            Button("取消", role: .cancel) {}
            Button("取关", role: .destructive) {
                if let f = forum { Task { await toggleFollow(f, follow: false) } }
            }
        } message: {
            Text("确定不再关注 \(forumName) 吗？")
        }
        .navigationDestination(isPresented: $forumDetailRoute) {
            ForumDetailPage(forumId: forum?.id ?? 0, forumName: forumName)
        }
        .navigationDestination(isPresented: Binding(get: { generalTabRoute != nil },
                                                    set: { if !$0 { generalTabRoute = nil } })) {
            if let tab = generalTabRoute {
                GeneralTabListPage(forumId: forum?.id ?? 0, forumName: forumName, tab: tab)
            }
        }
        .sheet(isPresented: $showNewPost) {
            ReplySheet(threadId: 0, forumId: forum?.id ?? 0, forumName: forumName,
                       threadTitle: "")
        }
        .safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) {
            if prefs.forumFabFunction != .hidden && (prefs.forumFabFunction != .post || canPost) {
                Button {
                    switch prefs.forumFabFunction {
                    case .post: showNewPost = true
                    case .refresh:
                        scrollToTop += 1
                        Task { await reload() }
                    case .top: scrollToTop += 1
                    case .hidden: break
                    }
                } label: {
                    Image(systemName: prefs.forumFabFunction.icon)
                        .font(.title3)
                        .frame(width: 44, height: 44)
                }
                .buttonBorderShape(.circle)
                .floatingButtonStyle(prominent: prefs.forumFabFunction == .post)
                .accessibilityLabel(prefs.forumFabFunction.label)
                .padding(.trailing, 20)
                .padding(.bottom, 12)
            }
        }
        .toast($toast)
        .task(id: query) { await reload() }
    }

    private var canPost: Bool {
        appState.isLoggedIn && !prefs.safeMode && (forum?.id ?? 0) > 0
    }

    @ViewBuilder
    private var content: some View {
        if cursor.query != query {
            if let errorText, !isLoading {
                UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark",
                                description: errorText, retry: { Task { await reload() } })
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    Color.clear.frame(height: 0).id("forum-list-top")
                    if errorText != nil {
                        Button("刷新失败，重试") { Task { await reload() } }
                            .font(.footnote)
                            .padding(12)
                    }
                    ThreadListView(threads: threads)
                    if !isLoading, let next = cursor.nextPage(for: query) {
                        if paginationError != nil {
                            Button("加载下一页失败，重试") { Task { await loadMore() } }
                                .font(.footnote)
                                .padding(16)
                                .disabled(isLoadingMore)
                        } else {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 16)
                                .task(id: next) { await loadMore() }
                        }
                    }
                }
            }
            .refreshable { await reload() }
            .onChange(of: scrollToTop) { _, _ in
                withAnimation { proxy.scrollTo("forum-list-top", anchor: .top) }
            }
            }
        }
    }

    @ViewBuilder
    private var forumHeader: some View {
        if let forum {
            HStack(spacing: 12) {
                AvatarView(url: URL(string: forum.avatar), size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(forum.name).font(.headline)
                    if !prefs.hideForumIntroAndStat {
                        if !forum.slogan.isEmpty {
                            Text(forum.slogan).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Text("关注 \(shortNum(Int64(forum.memberNum))) · 帖子 \(shortNum(Int64(forum.postNum)))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                forumActionButton(forum)
            }
            .padding(16)
            Divider()
        }
    }

    /// 头部主按钮：对齐 Android ForumPage.kt:290-310 三态
    /// 未关注 → 「关注」（点击关注）；已关注未签 → 「签到」；已签 → 「已签 N 天」（置灰）
    @ViewBuilder
    private func forumActionButton(_ forum: Tieba_FrsPage_ForumInfo) -> some View {
        let liked = forum.isLike == 1
        let signed = forum.signInInfo.userInfo.isSignIn == 1
        Button {
            Task {
                if !liked {
                    await toggleFollow(forum, follow: true)
                } else if !signed {
                    await sign(forum)
                }
            }
        } label: {
            HStack(spacing: 4) {
                if isSigning || isTogglingLike {
                    ProgressView().controlSize(.small)
                } else {
                    if liked && signed {
                        Image(systemName: "checkmark")
                            .font(.caption2.weight(.bold))
                    }
                    Text(buttonTitle(forum, liked: liked, signed: signed))
                        .font(.footnote.weight(.medium))
                }
            }
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
        .disabled(isSigning || isTogglingLike || (liked && signed))
    }

    private func buttonTitle(_ forum: Tieba_FrsPage_ForumInfo, liked: Bool, signed: Bool) -> String {
        if !liked { return "关注" }
        if signed { return "已签 \(forum.signInInfo.userInfo.contSignNum) 天" }
        return signStatus ?? "签到"
    }

    /// 关注/取关（Android ForumUiIntent.Like / unlike；取关带确认弹窗）
    private func toggleFollow(_ forum: Tieba_FrsPage_ForumInfo, follow: Bool) async {
        guard appState.isLoggedIn else {
            errorText = "请先登录"
            return
        }
        if AppPreferences.shared.safeMode && !follow {
            toast = "安全模式已开启，写操作被拦截"
            return
        }
        isTogglingLike = true
        defer { isTogglingLike = false }
        do {
            if follow {
                _ = try await TiebaWriteEndpoints.likeForum(forumId: Int64(forum.id),
                                                            forumName: forumName)
                updateForumLocally { $0.isLike = 1 }  // Int32 协议字段
                toast = "已关注 \(forumName)"
            } else {
                _ = try await TiebaWriteEndpoints.unlikeForum(forumId: Int64(forum.id),
                                                              forumName: forumName)
                updateForumLocally { $0.isLike = 0 }
                toast = "已取消关注 \(forumName)"
            }
        } catch {
            toast = error.localizedDescription
        }
    }

    /// 本地更新吧信息（struct 拷贝写回，按钮态即时变化，避免整页 reload 闪烁）
    private func updateForumLocally(_ mutate: (inout Tieba_FrsPage_ForumInfo) -> Void) {
        guard var f = forum else { return }
        mutate(&f)
        forum = f
    }

    private func sign(_ forum: Tieba_FrsPage_ForumInfo) async {
        guard appState.isLoggedIn else {
            errorText = "请先登录后再签到"
            return
        }
        isSigning = true
        defer { isSigning = false }
        // 签到必须带 tbs；缺失时先刷新账号（Android 的 tbs 随账号持久化）
        await appState.refreshTbsIfNeeded()
        do {
            let resp = try await TiebaWriteEndpoints.forumSign(forumName: forumName,
                                                               forumId: Int64(forum.id))
            // 本地回显已签状态（is_sign_in=1 + 连续天数），并弹出结果
            if let info = resp.user_info {
                updateForumLocally { f in
                    var si = f.signInInfo
                    var ui = si.userInfo
                    ui.isSignIn = Int32(info.is_sign_in?.value ?? 1)
                    if let cont = info.cont_sign_num?.value { ui.contSignNum = Int32(cont) }
                    si.userInfo = ui
                    f.signInInfo = si
                }
                signResult = info
                showSignResult = true
            } else {
                signStatus = "已签到"
            }
        } catch {
            toast = error.localizedDescription
        }
    }

    private func reload() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        let requestedQuery = query
        isLoading = true
        isLoadingMore = false
        errorText = nil
        paginationError = nil
        defer {
            if requestGeneration.isCurrent(generation) { isLoading = false }
        }
        do {
            let data = try await TiebaEndpoints.frsPage(
                client: .shared, forumName: forumName, page: 1,
                sortType: requestedQuery.sort, isGood: requestedQuery.isGood,
                goodClassifyId: requestedQuery.isGood ? 0 : nil)
            guard canCommit(requestedQuery, generation: generation) else { return }
            forum = data.forum
            threads = data.threadList.filter { !$0.isLive }
            threads.resolveAuthors(AuthorResolver.map(data.userList))
            cursor.commit(query: requestedQuery, page: 1, hasMore: data.page.hasMore_p != 0)
            generalTabs = data.navTabInfo.tab.filter { $0.isGeneralTab == 1 }
            // 记录浏览历史（type 1=吧）
            HistoryStore.record(type: 1, id: forumName, title: forumName,
                                subtitle: "", avatar: data.forum.avatar)
        } catch {
            guard canCommit(requestedQuery, generation: generation) else { return }
            errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        let requestedQuery = query
        guard !Task.isCancelled, !isLoading, !isLoadingMore,
              let next = cursor.nextPage(for: requestedQuery) else { return }
        let generation = requestGeneration.begin()
        isLoadingMore = true
        defer {
            if requestGeneration.isCurrent(generation) { isLoadingMore = false }
        }
        do {
            let data = try await TiebaEndpoints.frsPage(
                client: .shared, forumName: forumName, page: next,
                sortType: requestedQuery.sort, isGood: requestedQuery.isGood,
                goodClassifyId: requestedQuery.isGood ? 0 : nil)
            guard canCommit(requestedQuery, generation: generation) else { return }
            var more = data.threadList.filter { !$0.isLive }
            more.resolveAuthors(AuthorResolver.map(data.userList))
            threads += uniqueItems(more, existingIDs: Set(threads.map(\.tid)), id: \.tid)
            cursor.commit(query: requestedQuery, page: next, hasMore: data.page.hasMore_p != 0)
            paginationError = nil
        } catch {
            guard canCommit(requestedQuery, generation: generation) else { return }
            paginationError = error.localizedDescription
        }
    }

    private func canCommit(_ requestedQuery: Query, generation: UInt64) -> Bool {
        !Task.isCancelled && requestGeneration.isCurrent(generation) && query == requestedQuery
    }
}
