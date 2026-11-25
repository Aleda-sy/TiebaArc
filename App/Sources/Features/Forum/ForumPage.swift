import SwiftUI
import UIKit

/// 吧页（对应 Android `ForumPage`）：吧信息 + 帖子列表（最新/精华）+ 签到
@MainActor
struct ForumPage: View {
    let forumName: String

    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var forum: Tieba_FrsPage_ForumInfo?
    @State private var tab: ForumTab = .latest
    @State private var latestSort = 0          // 0=回复时间 1=发帖时间（Android ForumSortType）
    @State private var signStatus: String?
    @State private var isSigning = false
    /// 签到结果弹窗（对齐 Android ForumViewModel:100-112 经验/排名/连续天数）
    @State private var signResult: ForumSignResponse.UserInfo?
    @State private var showSignResult = false
    /// 关注确认取关弹窗
    @State private var showUnfollowConfirm = false
    @State private var isTogglingLike = false
    @State private var scrollToTop = 0
    @State private var reloadTrigger = 0
    @State private var headerOffsets: [ForumTab: CGFloat] = [:]
    @State private var toast: String?
    @State private var showNewPost = false
    @State private var forumDetailRoute = false
    @State private var generalTabRoute: GeneralTabListPage.TabInfo?
    @State private var generalTabs: [Tieba_FrsTabInfo] = []

    enum ForumTab: Hashable { case latest, good }

    private var animatedTab: Binding<ForumTab> {
        Binding(get: { tab }, set: { value in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { tab = value }
        })
    }

    private var titleOpacity: Double {
        Double(min(1, max(0, (-(headerOffsets[tab] ?? 0) - 48) / 64)))
    }

    var body: some View {
        TabView(selection: animatedTab) {
            forumFeed(.latest, sort: latestSort).tag(ForumTab.latest)
            forumFeed(.good, sort: 0).tag(ForumTab.good)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .nativePagingNavigation()
        .background(CommunityDesign.background)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(forumName)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(titleOpacity)
                    .accessibilityHidden(titleOpacity < 0.5)
            }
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
                        reloadTrigger += 1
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
    }

    private var canPost: Bool {
        appState.isLoggedIn && !prefs.safeMode && (forum?.id ?? 0) > 0
    }

    private func forumFeed(_ feedTab: ForumTab, sort: Int) -> some View {
        ForumThreadFeed(forumName: forumName, isGood: feedTab == .good, sort: sort,
                        isSelected: tab == feedTab, scrollToTop: scrollToTop,
                        reloadTrigger: reloadTrigger, header: { forumHeader },
                        filters: { forumFilter }, onData: { data in
            guard tab == feedTab else { return }
            forum = data.forum
            generalTabs = data.navTabInfo.tab.filter { $0.isGeneralTab == 1 }
        }, onHeaderOffset: { offset in
            let bounded = min(-48, max(-112, offset))
            if headerOffsets[feedTab] != bounded { headerOffsets[feedTab] = bounded }
        })
    }

    private var forumFilter: some View {
        Picker("帖子类型", selection: animatedTab) {
            Text("最新").tag(ForumTab.latest)
            Text("精华").tag(ForumTab.good)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(CommunityDesign.background)
    }

    private var forumHeader: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                RemoteImage(url: forum.flatMap { tiebaImageURL($0.avatar) })
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 6) {
                    Text(forum.flatMap { $0.name.isEmpty ? nil : $0.name } ?? forumName)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                    if !prefs.hideForumIntroAndStat {
                        if let forum {
                            Text("关注 \(shortNum(Int64(forum.memberNum))) · 帖子 \(shortNum(Int64(forum.postNum)))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 4)
                if let forum { forumActionButton(forum) }
            }
            if !prefs.hideForumIntroAndStat, let forum, !forum.slogan.isEmpty {
                EmoticonText(text: forum.slogan, font: .subheadline, pointSize: 15,
                             color: .secondary, lineLimit: 3)
                    .lineSpacing(3)
            }
        }
        .padding(CommunityDesign.cardInset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CommunityDesign.surface,
                    in: RoundedRectangle(cornerRadius: CommunityDesign.cardRadius, style: .continuous))
        .padding(.horizontal, CommunityDesign.horizontalInset)
        .padding(.top, 12)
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
            toast = "请先登录"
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
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { forum = f }
    }

    private func sign(_ forum: Tieba_FrsPage_ForumInfo) async {
        guard appState.isLoggedIn else {
            toast = "请先登录后再签到"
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

}

private struct ForumHeaderOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ForumScrollObserver: ViewModifier {
    let onOffset: (CGFloat) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                min(-48, max(-112, -(geometry.contentOffset.y + geometry.contentInsets.top)))
            } action: { _, offset in
                onOffset(offset)
            }
        } else {
            content.onPreferenceChange(ForumHeaderOffsetKey.self, perform: onOffset)
        }
    }
}

/// Each page owns its list and scroll view so changing tabs preserves the reader's position.
@MainActor
private struct ForumThreadFeed<Header: View, Filters: View>: View {
    let forumName: String
    let isGood: Bool
    let sort: Int
    let isSelected: Bool
    let scrollToTop: Int
    let reloadTrigger: Int
    @ViewBuilder let header: () -> Header
    @ViewBuilder let filters: () -> Filters
    let onData: (Tieba_FrsPage_FrsPageResponseData) -> Void
    let onHeaderOffset: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var appState: AppState
    @State private var threads: [Tieba_ThreadInfo] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var paginationError: String?
    @State private var cursor = QueryPageCursor<Int>()
    @State private var requests = RequestGeneration()
    @State private var loadedAccountUID = ""

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12, pinnedViews: [.sectionHeaders]) {
                    header()
                        .id("forum-list-top")
                    Section {
                        feedContent
                    } header: {
                        filters()
                    }
                }
                .padding(.bottom, 12)
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: ForumHeaderOffsetKey.self,
                            value: geometry.frame(in: .named("forum-scroll")).minY)
                    }
                }
            }
            .coordinateSpace(name: "forum-scroll")
            .floatingScrollEdge([.top, .bottom])
            .refreshable { await load(refresh: true) }
            .modifier(ForumScrollObserver(onOffset: onHeaderOffset))
            .onChange(of: scrollToTop) { _, _ in
                guard isSelected else { return }
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                    proxy.scrollTo("forum-list-top", anchor: .top)
                }
            }
            .onChange(of: reloadTrigger) { _, _ in
                guard isSelected else { return }
                Task { await load(refresh: true) }
            }
        }
        .task(id: "\(appState.account?.uid ?? "guest")/\(sort)") {
            let uid = appState.account?.uid ?? "guest"
            if loadedAccountUID != uid {
                threads = []
                cursor = QueryPageCursor()
                loadedAccountUID = uid
            }
            if cursor.query != sort { await load(refresh: true) }
        }
    }

    @ViewBuilder
    private var feedContent: some View {
        if cursor.query != sort {
            if let errorText, !isLoading {
                UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark",
                                description: errorText, retry: { Task { await load(refresh: true) } })
                    .frame(minHeight: 240)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 240)
            }
        } else {
            if errorText != nil {
                Button("刷新失败，重试") { Task { await load(refresh: true) } }
                    .font(.footnote)
                    .padding(12)
            }
            if threads.isEmpty, !isLoading {
                ContentUnavailableView("暂无帖子", systemImage: "text.bubble",
                                       description: Text(isGood ? "本吧暂时没有精华帖" : "稍后再来看看吧"))
            }
            ThreadListView(threads: threads)
            if !isLoading, let next = cursor.nextPage(for: sort) {
                if paginationError != nil {
                    Button("加载下一页失败，重试") { Task { await load(refresh: false) } }
                        .font(.footnote)
                        .padding(16)
                        .disabled(isLoadingMore)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .task(id: next) { await load(refresh: false) }
                }
            }
        }
    }

    private func load(refresh: Bool) async {
        guard !Task.isCancelled, refresh || (!isLoading && !isLoadingMore) else { return }
        let requestedSort = sort
        let uid = appState.account?.uid
        let page: Int
        if refresh {
            page = 1
            isLoading = true
            isLoadingMore = false
            errorText = nil
            paginationError = nil
        } else {
            guard let next = cursor.nextPage(for: requestedSort) else { return }
            page = next
            isLoadingMore = true
        }
        let generation = requests.begin()
        defer {
            if requests.isCurrent(generation) {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let data = try await TiebaEndpoints.frsPage(
                client: .shared, forumName: forumName, page: page,
                sortType: requestedSort, isGood: isGood, goodClassifyId: isGood ? 0 : nil)
            guard !Task.isCancelled, requests.isCurrent(generation), sort == requestedSort,
                  appState.account?.uid == uid else { return }
            var incoming = data.threadList.filter { !$0.isLive }
            incoming.resolveAuthors(AuthorResolver.map(data.userList))
            let prior = refresh ? [] : threads
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                threads = prior + uniqueItems(incoming, existingIDs: Set(prior.map(\.tid)), id: \.tid)
                cursor.commit(query: requestedSort, page: page, hasMore: data.page.hasMore_p != 0)
            }
            paginationError = nil
            onData(data)
            if refresh {
                HistoryStore.record(type: 1, id: forumName, title: forumName,
                                    subtitle: "", avatar: data.forum.avatar)
            }
        } catch {
            guard !Task.isCancelled, requests.isCurrent(generation), sort == requestedSort,
                  appState.account?.uid == uid else { return }
            if refresh { errorText = error.localizedDescription }
            else { paginationError = error.localizedDescription }
        }
    }
}
