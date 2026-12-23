import SwiftUI
import UIKit
import Observation

/// 吧页（对应 Android `ForumPage`）：吧信息 + 帖子列表（最新/精华）+ 签到
@MainActor
struct ForumPage: View {
    let forumName: String
    let preview: ForumPreview?

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable private var prefs = AppPreferences.shared
    @State private var forum: Tieba_FrsPage_ForumInfo?
    @State private var selection: ForumSelection = .latest
    @State private var latestSort: Int?        // nil 时读取本吧持久化偏好，默认 0
    @State private var signStatus: String?
    @State private var isSigning = false
    /// 签到结果弹窗（对齐 Android ForumViewModel:100-112 经验/排名/连续天数）
    @State private var signResult: ForumSignResponse.UserInfo?
    @State private var showSignResult = false
    /// 关注确认取关弹窗
    @State private var showUnfollowConfirm = false
    @State private var isTogglingLike = false
    @State private var headerOffset: CGFloat = 0
    @State private var latestFeed = ForumFeedState()
    @State private var goodFeed = ForumFeedState()
    @State private var toast: String?
    @State private var showNewPost = false
    @State private var categories: [ForumCategory] = []
    @State private var categoryFeeds: [Int32: ForumCategoryFeedState] = [:]
    @State private var categorySorts: [Int32: Int32] = [:]
    @State private var avatarFailed = false
    @State private var metadataUID: String?
    @State private var entryAccountUID: String?
    @State private var floatingRefreshVisible = true
    @State private var lastScrollOffset: CGFloat?
    @State private var refreshRequest = 0

    init(forumName: String, preview: ForumPreview? = nil) {
        self.forumName = forumName
        self.preview = preview
    }

    private var forumTitle: String {
        let name = displayedForum.flatMap { $0.name.isEmpty ? nil : $0.name }
            ?? preview.flatMap { $0.name.isEmpty ? nil : $0.name } ?? forumName
        return forumDisplayName(name)
    }

    private var currentUID: String { appState.account?.uid ?? "" }
    private var activeLatestSort: Int {
        if let latestSort { return latestSort }
        let memory = prefs.forumSortMemory(accountUID: currentUID, forumName: forumName)
        return memory.enabled ? memory.sort : 0
    }
    private var remembersForumSort: Bool {
        prefs.forumSortMemory(accountUID: currentUID, forumName: forumName).enabled
    }
    private var displayedForum: Tieba_FrsPage_ForumInfo? { metadataUID == currentUID ? forum : nil }
    private var displayedCategories: [ForumCategory] { metadataUID == currentUID ? categories : [] }
    private var selectedCategory: ForumCategory? {
        guard case .category(let id) = selection else { return nil }
        return displayedCategories.first { $0.id == id }
    }
    private var avatarURL: URL? {
        displayedForum.flatMap { tiebaImageURL($0.avatar) }
            ?? preview.flatMap { tiebaImageURL($0.avatar) }
            ?? ForumAvatarCache.shared.url(for: forumName)
    }
    private var forumIntro: String {
        displayedForum.flatMap { $0.slogan.isEmpty ? nil : $0.slogan } ?? preview?.intro ?? ""
    }
    private var forumLevel: Int32 {
        if let displayedForum { return displayedForum.userLevel }
        return entryAccountUID == nil || entryAccountUID == currentUID ? (preview?.level ?? 0) : 0
    }

    enum ForumSelection: Hashable { case latest, good, category(Int32) }

    private var titleOpacity: Double {
        Double(min(1, max(0, (-headerOffset - 32) / 48)))
    }

    var body: some View {
        forumFeed
        .background(Color(.systemBackground))
        .navigationTitle("")
        .nativeLeadingTitle(forumTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if horizontalSizeClass != .regular {
            ToolbarItem(placement: .principal) {
                Text(forumTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .opacity(horizontalSizeClass == .regular ? 1 : titleOpacity)
                    .accessibilityHidden(horizontalSizeClass != .regular && titleOpacity < 0.5)
            }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                // 吧内搜索（Android ForumSearchPostPage）
                TiebaRouteLink(value: AppRoute.forumSearch(name: forumName)) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.primary)
                }
                .tint(.primary)
                if canPost {
                    Button {
                        showNewPost = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                }
                Menu {
                    if horizontalSizeClass == .regular {
                        RegularColumnMenu()
                        Divider()
                    }
                    if selection == .latest {
                        Menu {
                            Button {
                                selectLatestSort(0)
                            } label: {
                                sortMenuLabel(
                                    "按回复时间",
                                    systemImage: activeLatestSort == 0 ? "checkmark" : "clock"
                                )
                            }
                            Button {
                                selectLatestSort(1)
                            } label: {
                                sortMenuLabel(
                                    "按发帖时间",
                                    systemImage: activeLatestSort == 1 ? "checkmark" : "calendar"
                                )
                            }
                            Divider()
                            Button {
                                toggleForumSortMemory()
                            } label: {
                                sortMenuLabel("记住本吧排序",
                                              systemImage: remembersForumSort ? "checkmark" : "pin")
                            }
                        } label: {
                            sortMenuLabel("排序方式", systemImage: "arrow.up.arrow.down")
                        }
                    }
                    if let category = selectedCategory, !category.sortOptions.isEmpty {
                        Menu {
                            ForEach(category.sortOptions) { option in
                                Button {
                                    categorySorts[category.id] = option.sourceID
                                } label: {
                                    sortMenuLabel(
                                        option.text,
                                        systemImage: activeCategorySort == option.sourceID
                                            ? "checkmark" : "arrow.up.arrow.down"
                                    )
                                }
                            }
                        } label: {
                            sortMenuLabel("排序方式", systemImage: "arrow.up.arrow.down")
                        }
                    }
                    if displayedForum != nil {
                        TiebaRouteLink(value: AppRoute.forumDetail(id: displayedForum?.id ?? 0, name: forumName)) {
                            Label("吧详情", systemImage: "info.circle")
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
                    if appState.isLoggedIn, displayedForum?.isLike == 1 {
                        Divider()
                        Button(role: .destructive) {
                            showUnfollowConfirm = true
                        } label: {
                            Label("取消关注本吧", systemImage: "person.badge.minus")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.primary)
                }
                .tint(.primary)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if floatingRefreshVisible {
                ForumFloatingRefreshButton(isLoading: activeLoading) {
                    refreshRequest += 1
                }
                .fixedSize()
                .padding(.trailing, 16)
                .padding(.bottom, horizontalSizeClass == .regular ? 10 : 14)
                .transition(.opacity.combined(with: .scale(scale: 0.88)))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: floatingRefreshVisible)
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
                if let f = displayedForum { Task { await toggleFollow(f, follow: false) } }
            }
        } message: {
            Text("确定不再关注 \(forumTitle) 吗？")
        }
        .sheet(isPresented: $showNewPost) {
            ReplySheet(threadId: 0, forumId: displayedForum?.id ?? 0, forumName: forumName,
                       threadTitle: "")
        }
        .toast($toast)
        .onChange(of: currentUID, initial: true) { _, uid in
            if let entryAccountUID, entryAccountUID == uid { return }
            entryAccountUID = uid
            latestSort = nil
            signStatus = nil
            signResult = nil
            showSignResult = false
            showUnfollowConfirm = false
            showNewPost = false
            isSigning = false
            isTogglingLike = false
            categories = []
            categoryFeeds = [:]
            categorySorts = [:]
            selection = .latest
        }
    }

    private var canPost: Bool {
        appState.isLoggedIn && !prefs.safeMode && (displayedForum?.id ?? 0) > 0
    }

    private var activeFeedState: ForumFeedState {
        selection == .latest ? latestFeed : goodFeed
    }

    private var activeLoading: Bool {
        if let category = selectedCategory {
            return categoryFeeds[category.id]?.isLoading == true
                || categoryFeeds[category.id]?.isLoadingMore == true
        }
        return activeFeedState.isLoading || activeFeedState.isLoadingMore
    }

    private var activeCategorySort: Int32 {
        guard let category = selectedCategory else { return -1 }
        return categorySorts[category.id] ?? category.initialSort
    }

    private func selectLatestSort(_ sort: Int) {
        latestSort = sort
        prefs.rememberForumSort(sort, accountUID: currentUID, forumName: forumName)
    }

    private func toggleForumSortMemory() {
        prefs.setForumSortMemory(enabled: !remembersForumSort, currentSort: activeLatestSort,
                                 accountUID: currentUID, forumName: forumName)
    }

    private func sortMenuLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .frame(width: 20, alignment: .center)
            Text(title)
        }
    }

    private var forumFeed: some View {
        ForumThreadFeed(forumName: forumName, isGood: selection == .good,
                        sort: selection == .latest ? activeLatestSort : 0,
                        state: selection == .latest ? latestFeed : goodFeed,
                        forumID: displayedForum?.id ?? 0,
                        category: selectedCategory,
                        categoryState: selectedCategory.flatMap { categoryFeeds[$0.id] },
                        categorySort: activeCategorySort,
                        displayTime: selection == .latest && activeLatestSort == 1 ? .created : .lastReply,
                        refreshRequest: refreshRequest,
                        header: { forumHeader },
                        filters: { forumFilter }, onData: { data in
            if metadataUID != currentUID {
                categories = []
                categoryFeeds = [:]
                categorySorts = [:]
            }
            forum = ForumMetadata.merging(data.forum, with: displayedForum)
            metadataUID = currentUID
            ForumAvatarCache.shared.remember(name: forumName, avatar: forum?.avatar ?? "")
            let resolved = ForumCategoryPolicy.updatedCategories(
                current: displayedCategories,
                responseHasTabs: data.hasNavTabInfo,
                tabs: data.navTabInfo.tab
            )
            let resolvedIDs = Set(resolved.map(\.id))
            categories = resolved
            categoryFeeds = categoryFeeds.filter { resolvedIDs.contains($0.key) }
            categorySorts = categorySorts.filter { resolvedIDs.contains($0.key) }
            for category in resolved where categoryFeeds[category.id] == nil {
                categoryFeeds[category.id] = ForumCategoryFeedState()
            }
            for category in resolved where categorySorts[category.id] == nil {
                categorySorts[category.id] = category.initialSort
            }
            if case .category(let id) = selection, !resolved.contains(where: { $0.id == id }) {
                selection = .latest
            }
        }, onHeaderOffset: { offset in
            let bounded = min(0, max(-80, offset))
            if headerOffset != bounded { headerOffset = bounded }
        }, onScrollOffset: { offset in
            let visible = ForumFloatingRefreshVisibility.next(
                isVisible: floatingRefreshVisible,
                previousOffset: lastScrollOffset,
                offset: offset)
            lastScrollOffset = offset
            if visible != floatingRefreshVisible { floatingRefreshVisible = visible }
        })
    }

    private var forumFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                forumTabButton("最新", selection: .latest)
                forumTabButton("精华", selection: .good)
                ForEach(displayedCategories) { category in
                    forumTabButton(category.name, selection: .category(category.id))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .adaptiveReadingWidth()
        .accessibilityIdentifier("forum.categoryTabs")
    }

    private func forumTabButton(_ title: String, selection target: ForumSelection) -> some View {
        let selected = selection == target
        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) {
                selection = target
            }
        } label: {
            Text(title)
                .font(.footnote.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .contentShape(Capsule())
        }
        .compactTabButtonStyle(prominent: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("forum.tab.\(target)")
    }

    private var forumHeader: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                forumAvatar
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(forumTitle)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    if forumLevel > 0 {
                        Text("Lv.\(forumLevel)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
                            .fixedSize()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let forum = displayedForum { forumActionButton(forum) }
            }
            if !prefs.hideForumIntroAndStat {
                if let forum = displayedForum {
                    Text(ForumHeaderStatistics(memberCount: Int64(forum.memberNum),
                                               postCount: Int64(forum.postNum)).text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("forum.headerStatistics")
                }
                if !forumIntro.isEmpty {
                    EmoticonText(text: forumIntro, font: .subheadline, pointSize: 15,
                                 color: .secondary, lineLimit: nil)
                        .lineSpacing(3)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveReadingWidth()
        .accessibilityIdentifier("forum.compactHeader")
    }

    private var forumAvatar: some View {
        let url = avatarURL
        return ZStack {
            RoundedRectangle(cornerRadius: 16).fill(Color.accentColor.opacity(0.12))
            Text(String(forumName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)))
                .font(.title.weight(.semibold))
                .foregroundStyle(.primary)
            if let url, !avatarFailed {
                KFImage(url)
                    .placeholder { Color.clear }
                    .onFailure { _ in avatarFailed = true }
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onChange(of: url) { _, _ in avatarFailed = false }
        .accessibilityHidden(true)
    }

    /// 头部主按钮：对齐 Android ForumPage.kt:290-310 三态
    /// 未关注 → 「关注」（点击关注）；已关注未签 → 「签到」；已签 → 「已签 N 天」（置灰）
    @ViewBuilder
    private func forumActionButton(_ forum: Tieba_FrsPage_ForumInfo) -> some View {
        let liked = forum.isLike == 1
        let signed = forum.signInInfo.userInfo.isSignIn == 1
        let button = Button {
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
        .fixedSize()
        .disabled(isSigning || isTogglingLike || (liked && signed))
        if liked && signed {
            button.buttonStyle(.bordered).controlSize(.small)
        } else {
            button.buttonStyle(.borderedProminent).controlSize(.small)
        }
    }

    private func buttonTitle(_ forum: Tieba_FrsPage_ForumInfo, liked: Bool, signed: Bool) -> String {
        if !liked { return "关注" }
        if signed { return "已签 \(forum.signInInfo.userInfo.contSignNum) 天" }
        return signStatus ?? "签到"
    }

    /// 关注/取关（Android ForumUiIntent.Like / unlike；取关带确认弹窗）
    private func toggleFollow(_ forum: Tieba_FrsPage_ForumInfo, follow: Bool) async {
        let uid = currentUID
        guard appState.isLoggedIn else {
            toast = "请先登录"
            return
        }
        if AppPreferences.shared.safeMode {
            toast = "安全模式已开启，写操作被拦截"
            return
        }
        isTogglingLike = true
        defer { if currentUID == uid { isTogglingLike = false } }
        do {
            if follow {
                _ = try await TiebaWriteEndpoints.likeForum(forumId: Int64(forum.id),
                                                            forumName: forumName)
                guard currentUID == uid else { return }
                updateForumLocally { $0.isLike = 1 }  // Int32 协议字段
                toast = "已关注 \(forumTitle)"
            } else {
                _ = try await TiebaWriteEndpoints.unlikeForum(forumId: Int64(forum.id),
                                                              forumName: forumName)
                guard currentUID == uid else { return }
                updateForumLocally { $0.isLike = 0 }
                toast = "已取消关注 \(forumTitle)"
            }
        } catch {
            guard currentUID == uid else { return }
            toast = error.localizedDescription
        }
    }

    /// 本地更新吧信息（struct 拷贝写回，按钮态即时变化，避免整页 reload 闪烁）
    private func updateForumLocally(_ mutate: (inout Tieba_FrsPage_ForumInfo) -> Void) {
        guard var f = displayedForum else { return }
        mutate(&f)
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { forum = f }
    }

    private func sign(_ forum: Tieba_FrsPage_ForumInfo) async {
        let uid = currentUID
        guard appState.isLoggedIn else {
            toast = "请先登录后再签到"
            return
        }
        isSigning = true
        defer { if currentUID == uid { isSigning = false } }
        // 签到必须带 tbs；缺失时先刷新账号（Android 的 tbs 随账号持久化）
        await appState.refreshTbsIfNeeded()
        guard currentUID == uid else { return }
        do {
            let resp = try await TiebaWriteEndpoints.forumSign(forumName: forumName,
                                                               forumId: Int64(forum.id))
            guard currentUID == uid else { return }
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
            guard currentUID == uid else { return }
            toast = error.localizedDescription
        }
    }

}

private struct ForumHeaderOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ForumHeaderHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct ForumScrollObserver: ViewModifier {
    let onOffset: (CGFloat) -> Void
    var onDistance: (CGFloat) -> Void = { _ in }

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, offset in
                onOffset(-offset)
                onDistance(offset)
            }
        } else {
            content.onPreferenceChange(ForumHeaderOffsetKey.self) { offset in
                onOffset(offset)
                onDistance(-offset)
            }
        }
    }
}

/// Retained by ForumPage so changing the active segment does not discard either cursor.
@MainActor
@Observable
final class ForumFeedState {
    var snapshot = ForumFeedSnapshot()
    var pinnedExpanded = false
    var isLoading = false
    var isLoadingMore = false
    var errorText: String?
    var paginationError: String?
    var cursor = QueryPageCursor<Int>()
    var requests = RequestGeneration()
    var loadedAccountUID = ""
    var activeSort: Int?
    var hasRevalidated = false

    func prepare(accountUID: String, sort: Int = 0) {
        guard loadedAccountUID != accountUID || activeSort != sort else { return }
        _ = requests.begin()
        snapshot = ForumFeedSnapshot()
        pinnedExpanded = false
        cursor = QueryPageCursor()
        errorText = nil
        paginationError = nil
        isLoading = false
        isLoadingMore = false
        loadedAccountUID = accountUID
        activeSort = sort
        hasRevalidated = false
    }
}

struct ForumFeedIdentity: Hashable {
    let accountUID: String
    let isGood: Bool
    let sort: Int
}

/// One vertical scroll view owns the header, naturally scrolling filter and active feed.
@MainActor
private struct ForumThreadFeed<Header: View, Filters: View>: View {
    let forumName: String
    let isGood: Bool
    let sort: Int
    let state: ForumFeedState
    let forumID: Int64
    let category: ForumCategory?
    let categoryState: ForumCategoryFeedState?
    let categorySort: Int32
    let displayTime: ThreadDisplayTime
    let refreshRequest: Int
    @ViewBuilder let header: () -> Header
    @ViewBuilder let filters: () -> Filters
    let onData: (Tieba_FrsPage_FrsPageResponseData) -> Void
    let onHeaderOffset: (CGFloat) -> Void
    let onScrollOffset: (CGFloat) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppState.self) private var appState
    @State private var scrollDistance: CGFloat = 0
    @State private var headerHeight: CGFloat = 0

    private var identity: ForumFeedIdentity {
        ForumFeedIdentity(accountUID: appState.account?.uid ?? "", isGood: isGood, sort: sort)
    }

    private var categoryQuery: ForumCategoryQuery? {
        guard let category, forumID > 0 else { return nil }
        return ForumCategoryQuery(accountUID: appState.account?.uid ?? "", forumID: forumID,
                                  categoryID: category.id, sort: categorySort)
    }

    private var taskIdentity: String {
        if let categoryQuery {
            return "category/\(categoryQuery.accountUID)/\(categoryQuery.forumID)/"
                + "\(categoryQuery.categoryID)/\(categoryQuery.sort)"
        }
        return "forum/\(identity.accountUID)/\(identity.isGood)/\(identity.sort)"
    }

    private enum ScrollAnchor {
        static var top: String { "forum-feed-top" }
        static var filters: String { "forum-feed-filters" }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    header()
                        .id(ScrollAnchor.top)
                        .background {
                            GeometryReader { geometry in
                                Color.clear.preference(key: ForumHeaderHeightKey.self, value: geometry.size.height)
                            }
                        }
                    filters().id(ScrollAnchor.filters)
                    feedContent
                }
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: ForumHeaderOffsetKey.self,
                            value: geometry.frame(in: .named("forum-scroll")).minY)
                    }
                }
            }
            .background(Color(.systemBackground))
            .coordinateSpace(name: "forum-scroll")
            .scrollBounceBehavior(.always, axes: .vertical)
            .floatingScrollEdge(.vertical)
            .refreshable { await load(refresh: true) }
            .onPreferenceChange(ForumHeaderHeightKey.self) { headerHeight = $0 }
            .modifier(ForumScrollObserver(
                onOffset: onHeaderOffset,
                onDistance: {
                    scrollDistance = $0
                    onScrollOffset($0)
                }))
            .onChange(of: refreshRequest) { _, _ in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                    proxy.scrollTo(ScrollAnchor.top, anchor: .top)
                }
                Task { @MainActor in
                    if !reduceMotion {
                        try? await Task.sleep(for: .milliseconds(300))
                    }
                    guard !Task.isCancelled else { return }
                    await load(refresh: true)
                }
            }
            .task(id: taskIdentity) {
                if let categoryState, let categoryQuery {
                    categoryState.prepare(query: categoryQuery)
                    if headerHeight > 0, scrollDistance > headerHeight + 44 {
                        proxy.scrollTo(ScrollAnchor.filters, anchor: .top)
                    }
                    if !categoryState.hasRevalidated { await loadCategory(refresh: true) }
                    return
                }
                let requestedIdentity = identity
                state.prepare(accountUID: requestedIdentity.accountUID, sort: requestedIdentity.sort)
                // Clicking a visible segment keeps the header exactly where it was.
                // A toolbar sort change from deep in the list anchors only to the filters.
                if headerHeight > 0, scrollDistance > headerHeight + 44 {
                    proxy.scrollTo(ScrollAnchor.filters, anchor: .top)
                }
                if state.cursor.query != sort {
                    let generation = state.requests.begin()
                    let key = snapshotKey(for: requestedIdentity)
                    if let cached = ForumSnapshotStore.shared.cached(for: key) {
                        install(cached.response, page: 1, query: requestedIdentity.sort, refreshing: true)
                    } else if let cached = await ForumSnapshotStore.shared.restore(for: key) {
                        guard !Task.isCancelled, state.requests.isCurrent(generation),
                              state.loadedAccountUID == requestedIdentity.accountUID,
                              state.activeSort == requestedIdentity.sort,
                              identity == requestedIdentity else { return }
                        install(cached.response, page: 1, query: requestedIdentity.sort, refreshing: true)
                    }
                    guard !Task.isCancelled, state.requests.isCurrent(generation),
                          identity == requestedIdentity else { return }
                }
                if !state.hasRevalidated { await load(refresh: true) }
            }
        }
    }

    @ViewBuilder
    private var feedContent: some View {
        if let category, let categoryState, let categoryQuery {
            categoryContent(category, state: categoryState, query: categoryQuery)
        } else if state.loadedAccountUID != identity.accountUID || state.activeSort != sort
            || (state.snapshot.isEmpty && state.cursor.query != sort) {
            if state.loadedAccountUID == identity.accountUID, state.activeSort == sort,
               let errorText = state.errorText, !state.isLoading {
                UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark",
                                description: errorText, retry: { Task { await load(refresh: true) } })
                    .padding(.vertical, 24)
            } else {
                ProgressView("正在加载帖子")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 12)
            }
        } else {
            if state.isLoading {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            if state.errorText != nil {
                Button("刷新失败，重试") { Task { await load(refresh: true) } }
                    .font(.footnote)
                    .padding(12)
            }
            if state.snapshot.isEmpty, !state.isLoading {
                ContentUnavailableView("暂无帖子", systemImage: "text.bubble",
                                       description: Text(isGood ? "本吧暂时没有精华帖" : "稍后再来看看吧"))
            }
            if !state.snapshot.pinned.isEmpty { pinnedThreads }
            ThreadListView(threads: state.snapshot.regular, currentForumName: forumName,
                           displayTime: displayTime)
            if !state.isLoading, let next = state.cursor.nextPage(for: sort) {
                if state.paginationError != nil {
                    Button("加载下一页失败，重试") { Task { await load(refresh: false) } }
                        .font(.footnote)
                        .padding(16)
                        .disabled(state.isLoadingMore)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .task(id: "\(appState.account?.uid ?? "guest")/\(isGood)/\(sort)/\(next)") {
                            await load(refresh: false)
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func categoryContent(_ category: ForumCategory, state: ForumCategoryFeedState,
                                 query: ForumCategoryQuery) -> some View {
        if state.activeQuery != query || (state.threads.isEmpty && !state.hasRevalidated) {
            if state.activeQuery == query, let errorText = state.errorText, !state.isLoading {
                UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark",
                                description: errorText,
                                retry: { Task { await loadCategory(refresh: true) } })
                    .padding(.vertical, 24)
            } else {
                ProgressView("正在加载\(category.name)")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.vertical, 12)
            }
        } else {
            if state.isLoading {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            if state.errorText != nil {
                Button("刷新失败，重试") { Task { await loadCategory(refresh: true) } }
                    .font(.footnote)
                    .padding(12)
            }
            if state.threads.isEmpty, !state.isLoading {
                ContentUnavailableView("暂无帖子", systemImage: "text.bubble",
                                       description: Text("这个分类暂时没有内容"))
            }
            ThreadListView(threads: state.threads, currentForumName: forumName,
                           displayTime: .lastReply)
            if !state.isLoading, let next = state.cursor.nextPage(for: query) {
                if state.paginationError != nil {
                    Button("加载下一页失败，重试") {
                        Task { await loadCategory(refresh: false) }
                    }
                    .font(.footnote)
                    .padding(16)
                    .disabled(state.isLoadingMore)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .task(id: "\(query.accountUID)/\(query.forumID)/\(query.categoryID)/\(query.sort)/\(next)") {
                            await loadCategory(refresh: false)
                        }
                }
            }
        }
    }

    private var pinnedThreads: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(state.snapshot.visiblePinned(expanded: state.pinnedExpanded), id: \.tid) { thread in
                TiebaRouteLink(value: FeedNavigationContext(currentForumName: forumName).threadRoute(for: thread)) {
                    HStack(spacing: 8) {
                        CommunityBadge(title: "置顶", tint: .red)
                        EmoticonText(text: thread.title.isEmpty ? thread.abstractText : thread.title,
                                     font: .subheadline, pointSize: 15, lineLimit: 1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider()
            }
            if state.snapshot.pinned.count > 2 {
                Button {
                    withAnimation(CommunityDesign.animation(reduceMotion: reduceMotion)) {
                        state.pinnedExpanded.toggle()
                    }
                } label: {
                    HStack {
                        Text(state.pinnedExpanded ? "收起置顶帖" : "展开全部 \(state.snapshot.pinned.count) 条置顶帖")
                        Spacer()
                        Image(systemName: state.pinnedExpanded ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .adaptiveReadingWidth()
        .accessibilityIdentifier("forum.pinnedThreads")
    }

    private func load(refresh: Bool) async {
        if category != nil {
            await loadCategory(refresh: refresh)
            return
        }
        guard !Task.isCancelled, refresh || (!state.isLoading && !state.isLoadingMore) else { return }
        let requestedSort = sort
        let uid = appState.account?.uid
        let key = snapshotKey(for: identity)
        let page: Int
        if refresh {
            page = 1
            state.isLoading = true
            state.isLoadingMore = false
            state.errorText = nil
            state.paginationError = nil
        } else {
            guard let next = state.cursor.nextPage(for: requestedSort) else { return }
            page = next
            state.isLoadingMore = true
        }
        let generation = state.requests.begin()
        defer {
            if state.requests.isCurrent(generation) {
                state.isLoading = false
                state.isLoadingMore = false
            }
        }
        do {
            let data = try await TiebaEndpoints.frsPage(
                client: .shared, forumName: forumName, page: page,
                sortType: requestedSort, isGood: isGood, goodClassifyId: isGood ? 0 : nil)
            guard !Task.isCancelled, state.requests.isCurrent(generation), sort == requestedSort,
                  appState.account?.uid == uid else { return }
            install(data, page: page, query: requestedSort, refreshing: refresh)
            state.paginationError = nil
            if refresh {
                state.hasRevalidated = true
                HistoryStore.record(type: 1, id: forumName, title: forumName,
                                    subtitle: data.forum.slogan, avatar: data.forum.avatar)
                await ForumSnapshotStore.shared.save(data, for: key)
            }
        } catch {
            guard !Task.isCancelled, state.requests.isCurrent(generation), sort == requestedSort,
                  appState.account?.uid == uid else { return }
            if refresh { state.errorText = error.localizedDescription }
            else { state.paginationError = error.localizedDescription }
        }
    }

    private func loadCategory(refresh: Bool) async {
        guard !Task.isCancelled, let category, let categoryState, let query = categoryQuery else { return }
        guard refresh || (!categoryState.isLoading && !categoryState.isLoadingMore) else { return }
        let page: Int
        if refresh {
            page = 1
            categoryState.isLoading = true
            categoryState.isLoadingMore = false
            categoryState.errorText = nil
            categoryState.paginationError = nil
        } else {
            guard let next = categoryState.cursor.nextPage(for: query) else { return }
            page = next
            categoryState.isLoadingMore = true
        }
        let generation = categoryState.requests.begin()
        defer {
            if categoryState.requests.isCurrent(generation), categoryState.activeQuery == query {
                categoryState.isLoading = false
                categoryState.isLoadingMore = false
            }
        }
        do {
            let response = try await TiebaExtraEndpoints.generalTabList(
                client: .shared,
                tabId: category.id,
                forumId: query.forumID,
                page: page,
                tabName: category.name,
                sortType: Int(query.sort),
                tabType: Int(category.type),
                isDefaultNavTab: category.isDefault ? 1 : 0,
                lastThreadId: categoryState.paginationAnchor(refreshing: refresh)
            )
            guard !Task.isCancelled, categoryState.requests.isCurrent(generation),
                  categoryState.activeQuery == query else { return }
            categoryState.install(response, page: page, query: query, refreshing: refresh)
            categoryState.paginationError = nil
        } catch {
            guard !Task.isCancelled, categoryState.requests.isCurrent(generation),
                  categoryState.activeQuery == query else { return }
            if refresh { categoryState.errorText = error.localizedDescription }
            else { categoryState.paginationError = error.localizedDescription }
        }
    }

    private func snapshotKey(for identity: ForumFeedIdentity) -> ForumSnapshotStore.Key {
        .init(uid: identity.accountUID, forumName: forumName, isGood: identity.isGood, sort: identity.sort)
    }

    private func install(_ data: Tieba_FrsPage_FrsPageResponseData, page: Int, query: Int, refreshing: Bool) {
        var incoming = data.threadList.filter { !$0.isLive }
        incoming.resolveAuthors(AuthorResolver.map(data.userList))
        ForumAvatarCache.shared.prewarm(forumPage: data, forumName: forumName)
        state.snapshot.commit(incoming, refreshing: refreshing, sort: query)
        state.cursor.commit(query: query, page: page, hasMore: data.page.hasMore_p != 0)
        onData(data)
    }
}
