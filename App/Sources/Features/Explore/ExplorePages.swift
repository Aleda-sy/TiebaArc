import SwiftUI

// MARK: - 热榜页（对应 Android `HotPage`：/c/f/forum/hotThreadList?cmd=309661）

@MainActor
struct HotPage: View {
    @State private var threads: [Tieba_ThreadInfo] = []
    @State private var isLoading = false
    @State private var errorText: String?

    var body: some View {
        Group {
            Group {
                if isLoading && threads.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, threads.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "flame",
                                    description: err)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(threads.enumerated()), id: \.element.tid) { idx, t in
                                TiebaRouteLink(value: AppRoute.thread(id: t.tid, title: t.title, forumId: t.forumID)) {
                                HStack(alignment: .top, spacing: 12) {
                                    Text("\(idx + 1)")
                                        .font(.headline.monospacedDigit())
                                        .foregroundStyle(idx < 3 ? Color.red : Color.secondary)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 4) {
                                        if t.title.isEmpty {
                                            EmoticonText(text: t.abstractText, font: .subheadline,
                                                         pointSize: 15, color: .primary, lineLimit: 2)
                                        } else {
                                            EmoticonText(text: t.title, font: .subheadline,
                                                         pointSize: 15, color: .primary, lineLimit: 2)
                                                .multilineTextAlignment(.leading)
                                        }
                                        HStack(spacing: 8) {
                                            if !t.forumName.isEmpty {
                                                Text(forumDisplayName(t.forumName)).font(.caption2).foregroundStyle(.blue)
                                            }
                                            Label(shortNum(Int64(t.agreeNum)), systemImage: "hand.thumbsup")
                                                .font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer()
                                    // 封面固定右侧（对齐 Android 热榜卡片）
                                    if let cover = t.mediaURLs.first ?? t.videoThumbnailURL {
                                        RemoteImage(url: cover, allowsRetry: false)
                                            .frame(width: 88, height: 88)
                                            .clipShape(RoundedRectangle(cornerRadius: 12))
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 14)
                                .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                    .refreshable { await load() }
                }
            }
            .navigationTitle("热榜")
            .background(Color(.systemGroupedBackground))
            .task { if threads.isEmpty { await load() } }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await TiebaExtraEndpoints.hotThreadList(client: .shared)
            threads = data.threadInfo
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - 关注动态页（对应 Android `ConcernPage`：/c/f/concern/userlike?cmd=309474）

struct ConcernPage: View {
    var body: some View {
        ConcernFeedView()
            .navigationTitle("关注动态")
    }
}

// MARK: - 进吧页（对应 Android `HomePage`：关注吧 + 浏览过的吧 + 推荐）

@MainActor
struct HomeFeedPage: View {
    @Environment(AppState.self) private var appState
    @Environment(\.openTiebaRoute) private var openRoute
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var navigationGate = ForumNavigationGate()
    @State private var likeForums: [Tieba_ForumRecommend_LikeForum] = []
    @State private var sortedForums: [Tieba_ForumRecommend_LikeForum] = []
    @State private var historyForums: [Tieba_HistoryForumInfo] = []
    @State private var localRecentForums: [HistoryStore.Item] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var toast: String?
    @State private var showSignSettings = false
    @State private var showLogin = false
    @State private var loadedUID: String?
    @State private var requests = RequestGeneration()
    @Bindable private var prefs = AppPreferences.shared

    private var currentUID: String { appState.account?.uid ?? "" }

    private var visibleSnapshot: ForumTabSnapshot {
        if loadedUID == currentUID {
            return ForumTabSnapshot(likeForums: likeForums, historyForums: historyForums)
        }
        return TabSnapshotStore.shared.cachedForums(uid: currentUID)
            ?? ForumTabSnapshot(likeForums: [], historyForums: [])
    }

    private var visibleSortedForums: [Tieba_ForumRecommend_LikeForum] {
        loadedUID == currentUID ? sortedForums : sortForums(visibleSnapshot.likeForums)
    }

    /// Android HomePage 排序：0 热度 / 1 发帖时间(按吧ID代理) / 2 等级 / 3 名称；
    /// 自定义置顶优先；输入变化时更新缓存，避免页面重绘时重复排序。
    private func updateSortedForums() {
        sortedForums = sortForums(likeForums)
    }

    private func sortForums(_ forums: [Tieba_ForumRecommend_LikeForum]) -> [Tieba_ForumRecommend_LikeForum] {
        var list = forums
        switch prefs.homeForumSort {
        case 1: list.sort { ($0.forumID, $1.forumName) > ($1.forumID, $0.forumName) }
        case 2: list.sort { ($0.levelID, $1.forumName) > ($1.levelID, $0.forumName) }
        case 3: list.sort { $0.forumName < $1.forumName }
        default: break // 热度：保持服务端序
        }
        var pinnedRanks: [String: Int] = [:]
        for (rank, name) in prefs.pinnedForums.enumerated() where pinnedRanks[name] == nil {
            pinnedRanks[name] = rank
        }
        var pinnedList: [Tieba_ForumRecommend_LikeForum] = []
        var rest: [Tieba_ForumRecommend_LikeForum] = []
        for f in list {
            if pinnedRanks[f.forumName] != nil { pinnedList.append(f) } else { rest.append(f) }
        }
        pinnedList.sort {
            (pinnedRanks[$0.forumName] ?? .max) < (pinnedRanks[$1.forumName] ?? .max)
        }
        return pinnedList + rest
    }

    private var usesForumGrid: Bool {
        horizontalSizeClass == .regular || prefs.forumTwoColumn
    }

    private var forumColumns: [GridItem] {
        if horizontalSizeClass == .regular {
            return [GridItem(.adaptive(minimum: 180), spacing: 10)]
        }
        return [GridItem(.flexible(), spacing: 10), GridItem(.flexible())]
    }

    var body: some View {
        content
    }

    private var content: some View {
        let snapshot = visibleSnapshot
        return Group {
            if !appState.isLoggedIn {
                loginGuidance
            } else if (isLoading || loadedUID != currentUID) && snapshot.likeForums.isEmpty && snapshot.historyForums.isEmpty {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = errorText, snapshot.likeForums.isEmpty && snapshot.historyForums.isEmpty {
                UnavailableView(title: "加载失败", systemImage: "list.bullet.rectangle",
                                description: err, retry: { Task { await load() } })
            } else {
                forumDirectory(snapshot)
            }
        }
        .navigationTitle("进吧")
        .background(Color(.systemGroupedBackground))
        .toast($toast)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showSignSettings = true } label: {
                    Image(systemName: "checkmark.seal")
                        .foregroundStyle(.primary)
                }
                .tint(.primary)
                .accessibilityLabel("一键签到")
                Button { navigate(to: .search) } label: {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.primary)
                }
                .tint(.primary)
                .accessibilityLabel("搜索")
                Menu {
                    // 排序方式（Android HomePage 菜单）
                    Picker("排序方式", selection: $prefs.homeForumSort) {
                        Text("按热度").tag(0)
                        Text("按发帖时间").tag(1)
                        Text("按等级").tag(2)
                        Text("按名称").tag(3)
                    }
                    Toggle("两列显示", isOn: $prefs.forumTwoColumn)
                    Toggle("显示最近访问吧", isOn: $prefs.showRecentForums)
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(.primary)
                }
                .tint(.primary)
                .accessibilityLabel("进吧选项")
            }
        }
        .sheet(isPresented: $showSignSettings, onDismiss: {
            Task { await load() }
        }) {
            SignSettingsSheet()
        }
        .sheet(isPresented: $showLogin) { LoginView() }
        .onAppear {
            navigationGate.reset()
            refreshLocalRecentForums()
        }
        .task(id: currentUID) {
            await load(restoringCache: true)
        }
        .onChange(of: likeForums, initial: true) { _, _ in
            updateSortedForums()
        }
        .onChange(of: prefs.homeForumSort) { _, _ in
            updateSortedForums()
        }
        .onChange(of: prefs.pinnedForums) { _, _ in
            updateSortedForums()
        }
    }

    private var loginGuidance: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("登录后查看关注的贴吧")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text("把感兴趣的贴吧放在一起，随时回来看看。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("去登录") { showLogin = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("forum.directory.login")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func forumDirectory(_ snapshot: ForumTabSnapshot) -> some View {
        let recent = RecentForumHistory.merged(local: localRecentForums,
                                               remote: snapshot.historyForums)
        return RootTabScrollView(tab: 1, isRefreshing: isLoading, onRefresh: { await load() }) {
            LazyVStack(alignment: .leading, spacing: 24) {
                if prefs.showRecentForums, !recent.isEmpty {
                    recentForums(recent)
                }
                VStack(alignment: .leading, spacing: 12) {
                    forumSectionTitle("关注的吧")
                    if snapshot.likeForums.isEmpty {
                        Text("暂无关注的吧，去搜索页发现感兴趣的贴吧吧")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if usesForumGrid {
                        LazyVGrid(columns: forumColumns, spacing: 10) {
                            ForEach(visibleSortedForums, id: \.forumID) { forum in
                                forumCard(forum)
                            }
                        }
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(visibleSortedForums, id: \.forumID) { forum in
                                forumRow(forum)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .adaptiveReadingWidth()
        }
        .refreshable { await load() }
        .rootTabScrollEdge()
    }

    private func recentForums(_ forums: [RecentForumItem]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            forumSectionTitle("最近访问")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(forums) { forum in
                        Button { navigate(to: .forum(forum.name, preview: forum.preview)) } label: {
                            VStack(spacing: 6) {
                                RemoteImage(url: tiebaImageURL(forum.avatar), allowsRetry: false)
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                Text(forumDisplayName(forum.name))
                                    .font(.caption2)
                                    .foregroundStyle(.primary)
                                    .lineLimit(2, reservesSpace: true)
                                    .multilineTextAlignment(.center)
                                    .frame(width: 76)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("forum.history.\(forum.name)")
                    }
                }
            }
        }
    }

    private func refreshLocalRecentForums() {
        localRecentForums = HistoryStore.all()
    }

    private struct SignSettingsSheet: View {
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            NavigationStack {
                OKSignSettingsView()
                    .tiebaNavigationDestinations()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button { dismiss() } label: {
                                Image(systemName: "xmark")
                                    .foregroundStyle(.primary)
                            }
                            .tint(.primary)
                            .accessibilityLabel("关闭签到")
                        }
                    }
            }
        }
    }

    private func forumSectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private func navigate(to route: AppRoute) {
        guard navigationGate.accept() else { return }
        openRoute(route)
    }

    /// 普通按钮由当前栈显式追加一次，避免 List 行把网格内多个链接合并触发。
    private func forumRow(_ f: Tieba_ForumRecommend_LikeForum) -> some View {
        Button { navigate(to: .forum(f.forumName, preview: ForumPreview(forum: f))) } label: {
            HStack(spacing: 12) {
                forumAvatar(f, side: 44, radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if prefs.isPinnedForum(f.forumName) {
                            Image(systemName: "pin.fill")
                                .font(.caption2).foregroundStyle(.orange)
                        }
                        Text(forumDisplayName(f.forumName))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                    }
                    if !f.content.isEmpty {
                        EmoticonText(text: f.content, font: .caption,
                                     pointSize: 12, color: .secondary, lineLimit: 1)
                    }
                }
                Spacer()
                if f.isSign != 0 {
                    Text("已签")
                        .font(.caption2).foregroundStyle(.green)
                } else {
                    Text("\(f.levelID)级")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .contextMenu { forumContextMenu(f) }
        .accessibilityIdentifier("forum.entry.\(f.forumName)")
    }

    /// 吧卡片（两列）：紧凑版——头像 + 吧名 + 等级（用户反馈：砍掉热帖行/箭头，优化空间）
    private func forumCard(_ f: Tieba_ForumRecommend_LikeForum) -> some View {
        Button { navigate(to: .forum(f.forumName, preview: ForumPreview(forum: f))) } label: {
            HStack(spacing: 10) {
                forumAvatar(f, side: 42, radius: 11)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 3) {
                        if prefs.isPinnedForum(f.forumName) {
                            Image(systemName: "pin.fill")
                                .font(.caption2).foregroundStyle(.orange)
                        }
                        Text(forumDisplayName(f.forumName))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2, reservesSpace: true)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 5) {
                        Text("Lv.\(f.levelID)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                        if f.isSign != 0 {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.caption2)
                                .foregroundStyle(.green)
                                .accessibilityLabel("已签到")
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .contextMenu { forumContextMenu(f) }
        .accessibilityIdentifier("forum.entry.\(f.forumName)")
    }

    private func forumAvatar(_ f: Tieba_ForumRecommend_LikeForum,
                             side: CGFloat, radius: CGFloat) -> some View {
        RemoteImage(url: tiebaImageURL(f.avatar), allowsRetry: false)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay {
                Image(systemName: "b.circle.fill")
                    .foregroundStyle(.blue)
                    .opacity(f.avatar.isEmpty ? 1 : 0)
            }
    }

    /// 吧行/卡片共用长按菜单（置顶即时重排）
    private func forumContextMenu(_ f: Tieba_ForumRecommend_LikeForum) -> some View {
        Group {
            Button {
                prefs.togglePinnedForum(f.forumName)
                toast = prefs.isPinnedForum(f.forumName) ? "已置顶 \(forumDisplayName(f.forumName))" : "已取消置顶"
            } label: {
                Label(prefs.isPinnedForum(f.forumName) ? "取消置顶" : "置顶",
                      systemImage: "pin")
            }
            Button {
                UIPasteboard.general.string = f.forumName
                toast = "吧名已复制"
            } label: {
                Label("复制吧名", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                Task { await unfollow(f) }
            } label: {
                Label("取消关注", systemImage: "person.minus")
            }
        }
    }

    /// 取关（确认由 contextMenu destructive 承担；成功后本地移除）
    private func unfollow(_ f: Tieba_ForumRecommend_LikeForum) async {
        guard AppPreferences.shared.safeMode == false else {
            toast = "安全模式已开启，写操作被拦截"
            return
        }
        let uid = currentUID
        do {
            _ = try await TiebaWriteEndpoints.unlikeForum(forumId: f.forumID,
                                                          forumName: f.forumName)
            guard !Task.isCancelled, currentUID == uid else { return }
            _ = requests.begin()
            isLoading = false
            likeForums.removeAll { $0.forumID == f.forumID }
            updateSortedForums()
            toast = "已取消关注 \(forumDisplayName(f.forumName))"
            await TabSnapshotStore.shared.saveForums(
                ForumTabSnapshot(likeForums: likeForums, historyForums: historyForums), uid: uid)
        } catch {
            guard !Task.isCancelled, currentUID == uid else { return }
            toast = error.localizedDescription
        }
    }

    private func install(_ snapshot: ForumTabSnapshot) {
        likeForums = snapshot.likeForums
        historyForums = snapshot.historyForums
        updateSortedForums()
        ForumAvatarCache.shared.prewarm(directory: snapshot)
    }

    private func load(restoringCache: Bool = false) async {
        let generation = requests.begin()
        let uid = currentUID
        guard appState.isLoggedIn else {
            install(ForumTabSnapshot(likeForums: [], historyForums: []))
            loadedUID = uid
            errorText = nil
            isLoading = false
            return
        }
        isLoading = true
        defer { if requests.isCurrent(generation) { isLoading = false } }
        if loadedUID != uid {
            install(TabSnapshotStore.shared.cachedForums(uid: uid)
                ?? ForumTabSnapshot(likeForums: [], historyForums: []))
            errorText = nil
            loadedUID = uid
        }
        if restoringCache, let cached = await TabSnapshotStore.shared.restoreForums(uid: uid) {
            guard !Task.isCancelled, requests.isCurrent(generation), currentUID == uid else { return }
            install(cached)
        }
        guard !Task.isCancelled, requests.isCurrent(generation), currentUID == uid else { return }
        do {
            let snapshot = try await TabSnapshotStore.shared.refreshForums(uid: uid)
            guard !Task.isCancelled, requests.isCurrent(generation), currentUID == uid else { return }
            install(snapshot)
            errorText = nil
        } catch {
            guard !Task.isCancelled, requests.isCurrent(generation), currentUID == uid else { return }
            if likeForums.isEmpty && historyForums.isEmpty { errorText = error.localizedDescription }
        }
    }
}

struct ForumNavigationGate {
    private var lastAcceptedAt: TimeInterval?

    mutating func accept(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        if let lastAcceptedAt, now - lastAcceptedAt < 0.5 { return false }
        lastAcceptedAt = now
        return true
    }

    mutating func reset() {
        lastAcceptedAt = nil
    }
}

@MainActor
struct ThreadStorePage: View {
    private struct StoredThread: Identifiable {
        let id: Int64
        let info: ThreadStoreResponse.StoreInfo
    }

    @Environment(AppState.self) private var appState
    @Bindable private var prefs = AppPreferences.shared
    @State private var items: [StoredThread] = []
    @State private var isLoading = false
    @State private var deleting = false
    @State private var errorText: String?
    @State private var paginationFailed = false
    @State private var hasMore = false
    @State private var offset = 0
    @State private var loadState = AccountScopedLoadState()

    var body: some View {
        Group {
            Group {
                if isLoading && items.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, items.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "star",
                                    description: err, retry: { Task { await load() } })
                } else if items.isEmpty {
                    UnavailableView(title: "还没有收藏", systemImage: "star",
                                    description: "在帖子页右上角可收藏喜欢的帖子")
                } else {
                    storeList
                }
            }
            .navigationTitle("我的收藏")
            .task(id: appState.account?.uid) {
                let uid = appState.account?.uid
                guard loadState.beginLoad(uid: uid) else { return }
                items = []
                offset = 0
                hasMore = false
                isLoading = false
                deleting = false
                errorText = nil
                paginationFailed = false
                await load()
                if !Task.isCancelled {
                    loadState.finishLoad(uid: uid)
                }
            }
        }
    }

    private var storeList: some View {
        List {
            if let errorText {
                Button(errorText) { Task { await load() } }.font(.footnote)
            }
            ForEach(items) { item in
                storeRow(item)
                    .deleteDisabled(prefs.safeMode || isLoading || deleting)
            }
            .onDelete { remove(at: $0) }
            paginationFooter
        }
        .listStyle(.insetGrouped)
        .refreshable { await load() }
    }

    private func storeRow(_ item: StoredThread) -> some View {
        let info = item.info
        let route = AppRoute.thread(id: item.id, title: info.title ?? "", forumId: 0,
                                    onlyLz: prefs.storeAutoLz, desc: prefs.storeAutoDesc)
        return TiebaRouteLink(value: route) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if info.is_deleted?.value == "1" {
                        Text("已删除").font(.caption2).foregroundStyle(.red)
                    }
                    EmoticonText(text: info.title ?? "", font: .subheadline,
                                 pointSize: 15, color: .primary, lineLimit: 2)
                }
                HStack(spacing: 8) {
                    if let name = info.forum_name, !name.isEmpty {
                        Text(forumDisplayName(name)).font(.caption2).foregroundStyle(.blue)
                    }
                    if let last = info.last_time?.value, !last.isEmpty {
                        Text(last).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var paginationFooter: some View {
        if hasMore && !deleting {
            if paginationFailed {
                Button("加载更多失败，重试") { Task { await load(refresh: false) } }
                    .disabled(isLoading)
            } else {
                LoadMoreFooter { await load(refresh: false) }.id(offset)
            }
        }
    }

    private func load(refresh: Bool = true) async {
        guard !Task.isCancelled, !isLoading, !deleting, refresh || hasMore else { return }
        let uid = appState.account?.uid
        isLoading = true
        defer { if appState.account?.uid == uid { isLoading = false } }
        let requestedOffset = refresh ? 0 : offset
        do {
            let resp = try await TiebaWriteEndpoints.threadStore(offset: requestedOffset)
            guard !Task.isCancelled, appState.account?.uid == uid else { return }
            guard let page = resp.store_thread else {
                throw TiebaAPIError.apiError(code: -1, message: "收藏响应缺少列表")
            }
            var seen = Set(refresh ? [] : items.map(\.id))
            let incoming = page.compactMap { info -> StoredThread? in
                guard let rawID = info.thread_id?.value, let id = Int64(rawID), id > 0,
                      seen.insert(id).inserted else { return nil }
                return StoredThread(id: id, info: info)
            }
            items = refresh ? incoming : items + incoming
            offset = requestedOffset + page.count
            hasMore = !page.isEmpty && !incoming.isEmpty
            errorText = nil
            paginationFailed = false
        } catch {
            guard !Task.isCancelled, appState.account?.uid == uid else { return }
            if refresh { errorText = error.localizedDescription }
            else { paginationFailed = true }
        }
    }

    private func remove(at offsets: IndexSet) {
        guard !isLoading, !deleting, !prefs.safeMode, let uid = appState.account?.uid else { return }
        let ids: [Int64] = offsets.compactMap { index in
            items.indices.contains(index) ? items[index].id : nil
        }
        deleting = true
        Task {
            defer { if appState.account?.uid == uid { deleting = false } }
            for id in ids {
                guard appState.account?.uid == uid, !prefs.safeMode else { return }
                do {
                    try await TiebaWriteEndpoints.removeStore(threadId: id)
                    guard appState.account?.uid == uid else { return }
                    if let index = items.firstIndex(where: { $0.id == id }) {
                        items.remove(at: index)
                        offset = max(0, offset - 1)
                    }
                } catch {
                    if appState.account?.uid == uid { errorText = error.localizedDescription }
                    return
                }
            }
        }
    }
}

/// Prevents account-scoped pushed lists from being torn down when the same
/// page reappears after reading a child route. A cancelled load remains
/// retryable; completing a load for an old account cannot mark a new one.
struct AccountScopedLoadState: Equatable {
    private(set) var loadedUID: String?
    private(set) var hasLoaded = false

    mutating func beginLoad(uid: String?) -> Bool {
        if hasLoaded && loadedUID == uid { return false }
        if loadedUID != uid { hasLoaded = false }
        loadedUID = uid
        return true
    }

    mutating func finishLoad(uid: String?) {
        guard loadedUID == uid else { return }
        hasLoaded = true
    }
}

// MARK: - 浏览历史页（对应 Android `HistoryPage`，本地持久化）

@MainActor
struct HistoryPageView: View {
    /// 双 tab（Android HistoryPage：贴子记录 / 经过贴吧）
    @State private var tab: Tab = .thread
    @State private var items: [HistoryStore.Item] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Tab: String, CaseIterable { case thread = "贴子记录"; case forum = "经过贴吧" }

    /// 按「今天 / 更早」分组（对齐 Android 分组头）
    private func grouped(for selectedTab: Tab) -> [(header: String, items: [HistoryStore.Item])] {
        let filtered = items.filter { selectedTab == .thread ? $0.type == 2 : $0.type == 1 }
        let cal = Calendar.current
        var today: [HistoryStore.Item] = []
        var earlier: [HistoryStore.Item] = []
        for item in filtered {
            if cal.isDateInToday(Date(timeIntervalSince1970: item.timestamp)) {
                today.append(item)
            } else {
                earlier.append(item)
            }
        }
        var groups: [(String, [HistoryStore.Item])] = []
        if !today.isEmpty { groups.append(("今天", today)) }
        if !earlier.isEmpty { groups.append(("更早", earlier)) }
        return groups
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("记录", selection: Binding(get: { tab }, set: { value in
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { tab = value }
            })) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            historyList(for: tab)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .navigationTitle("浏览历史")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空", systemImage: "trash", role: .destructive) {
                    HistoryStore.clear()
                    items = []
                }
                .disabled(items.isEmpty)
            }
        }
        .onAppear { items = HistoryStore.all() }
    }

    @ViewBuilder
    private func historyList(for selectedTab: Tab) -> some View {
        let groups = grouped(for: selectedTab)
        List {
            if groups.isEmpty {
                UnavailableView(title: "暂无记录", systemImage: "clock.arrow.circlepath")
                    .listRowSeparator(.hidden)
            }
            ForEach(groups, id: \.header) { group in
                Section(group.header) {
                    ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                        row(item)
                            .contextMenu {
                                Button(role: .destructive) {
                                    HistoryStore.remove(type: item.type, id: item.id)
                                    items = HistoryStore.all()
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                    }
                    .onDelete { offsets in
                        for index in offsets where group.items.indices.contains(index) {
                            let item = group.items[index]
                            HistoryStore.remove(type: item.type, id: item.id)
                        }
                        items = HistoryStore.all()
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollBounceBehavior(.always, axes: .vertical)
        .floatingScrollEdge(.vertical)
        .refreshable { items = HistoryStore.all() }
    }

    @ViewBuilder
    private func row(_ item: HistoryStore.Item) -> some View {
        if item.type == 1 {
            TiebaRouteLink(value: AppRoute.forum(item.id,
                                                preview: ForumPreview(name: item.id, avatar: item.avatar,
                                                                      intro: item.subtitle))) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(forumDisplayName(item.title.isEmpty ? item.id : item.title)).font(.subheadline)
                        Text(relativeTime(fromUnixSeconds: Int64(item.timestamp)))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "b.circle").foregroundStyle(.blue)
                }
            }
        } else {
            TiebaRouteLink(value: AppRoute.thread(id: Int64(item.id) ?? 0,
                                                  title: item.title, forumId: 0)) {
                VStack(alignment: .leading, spacing: 2) {
                    EmoticonText(text: item.title.isEmpty ? item.id : item.title,
                                 font: .subheadline, pointSize: 15, color: .primary, lineLimit: 2)
                    HStack {
                        if !item.subtitle.isEmpty {
                            Text(forumDisplayName(item.subtitle)).font(.caption2).foregroundStyle(.blue)
                        }
                        Text(relativeTime(fromUnixSeconds: Int64(item.timestamp)))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

@MainActor
struct UserPostListPage: View {
    let uid: Int64
    let name: String
    let isThread: Bool

    @State private var posts: [Tieba_PostInfoList] = []
    /// 官方回帖接口缺陷（is_thread=0 恒空，2026-09 起）→ eztb 只读镜像（Android 同策略）
    @State private var replies: [UserReplyItem] = []
    @State private var usingMirror = false
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorText: String?
    @State private var paginationFailed = false
    @State private var cursor = SequentialPageCursor()
    @State private var requests = RequestGeneration()
    @State private var hasMore = false

    var body: some View {
        Group {
            Group {
                if isLoading && posts.isEmpty && replies.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, posts.isEmpty && replies.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "doc.text",
                                    description: err, retry: { Task { await load(refresh: true) } })
                } else if usingMirror {
                    mirrorList
                } else {
                    officialList
                }
            }
            .navigationTitle(isThread ? "\(name)的主题贴" : "\(name)的回复")
            .navigationBarTitleDisplayMode(.inline)
            .task { if cursor.page == 0 { await load(refresh: true) } }
        }
    }

    /// 主题贴/官方回帖行
    private var officialList: some View {
        List {
            listNotice(isEmpty: posts.isEmpty)
            ForEach(Array(posts.enumerated()), id: \.offset) { _, post in
                TiebaRouteLink(value: AppRoute.thread(
                    id: Int64(bitPattern: post.threadID),
                    title: post.title,
                    forumId: Int64(bitPattern: post.forumID))) {
                    VStack(alignment: .leading, spacing: 10) {
                        if post.isThread != 0, !post.title.isEmpty {
                            EmoticonText(text: post.title, font: .headline,
                                         pointSize: 17, color: .primary, lineLimit: 2)
                        }
                        if !post.contentThread.isEmpty {
                            EmoticonText(text: post.contentThread, font: .subheadline,
                                         pointSize: 15, color: .secondary, lineLimit: 3)
                                .lineSpacing(3)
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
                    .padding(.vertical, 8)
                }
            }
            paginationFooter
        }
        .listStyle(.insetGrouped)
        .refreshable { await load(refresh: true) }
    }

    /// 镜像回帖行（Android UserPostPage 结构：回复内容 + 时间 + 原帖标题卡片）
    private var mirrorList: some View {
        List {
            listNotice(isEmpty: replies.isEmpty)
            ForEach(Array(replies.enumerated()), id: \.offset) { _, reply in
                TiebaRouteLink(value: AppRoute.thread(
                    id: Int64(reply.threadId ?? "") ?? 0,
                    title: reply.title ?? "",
                    forumId: reply.forumId ?? 0)) {
                    VStack(alignment: .leading, spacing: 6) {
                        EmoticonText(text: reply.content ?? "", font: .subheadline,
                                     pointSize: 15, color: .primary, lineLimit: 4)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineSpacing(3)
                        HStack(spacing: 8) {
                            if let fname = reply.forumName, !fname.isEmpty {
                                Text(forumDisplayName(fname)).font(.caption2).foregroundStyle(.blue)
                            }
                            Text(relativeTime(fromUnixSeconds: reply.createTime ?? 0))
                                .font(.caption2).foregroundStyle(.secondary)
                            if let to = reply.replyTo, !to.isEmpty {
                                Text("回复 @\(to)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        if let t = reply.title, !t.isEmpty {
                            // 原帖标题卡片（Android floorCard 样式）
                            EmoticonText(text: "原帖：\(t)", font: .caption,
                                         pointSize: 12, color: .secondary, lineLimit: 2)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(.tertiarySystemFill),
                                            in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            paginationFooter
        }
        .listStyle(.insetGrouped)
        .refreshable { await load(refresh: true) }
    }

    @ViewBuilder
    private func listNotice(isEmpty: Bool) -> some View {
        if let errorText {
            Text("刷新失败：\(errorText)")
                .font(.footnote).foregroundStyle(.secondary)
        } else if isEmpty, !isLoading {
            Text(isThread ? "暂无主题贴" : "暂无回复")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var paginationFooter: some View {
        if hasMore, !isLoading {
            if paginationFailed {
                Button("加载下一页失败，重试") { Task { await load(refresh: false) } }
                    .disabled(isLoadingMore)
            } else {
                LoadMoreFooter { await load(refresh: false) }.id(cursor.page)
            }
        }
    }

    private func load(refresh: Bool) async {
        guard !Task.isCancelled, refresh || (!isLoading && !isLoadingMore && hasMore) else { return }
        let page = cursor.requestedPage(refresh: refresh)
        let generation = requests.begin()
        isLoading = refresh
        isLoadingMore = !refresh
        defer {
            if requests.isCurrent(generation) {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            // 首页成功时原子替换列表和数据源。同一轮翻页始终沿用首页选定的源。
            var loadMirror = !refresh && usingMirror
            var official: [Tieba_PostInfoList] = []
            if !loadMirror {
                let response = try await TiebaExtraEndpoints.userPost(
                    client: .shared, uid: uid, page: page, isThread: isThread)
                official = response.postList
                loadMirror = refresh && !isThread && official.isEmpty
            }
            guard !Task.isCancelled, requests.isCurrent(generation) else { return }
            let mirror = loadMirror ? try await UserReplyMirror.fetch(uid: uid, page: page) : []
            guard !Task.isCancelled, requests.isCurrent(generation) else { return }
            let oldPosts = refresh ? [] : posts
            let oldReplies = refresh ? [] : replies
            if loadMirror {
                posts = []
                let added = uniqueItems(mirror, existingIDs: Set(oldReplies.map(Self.mirrorID)), id: Self.mirrorID)
                replies = oldReplies + added
                hasMore = !added.isEmpty
            } else {
                replies = []
                let added = uniqueItems(official, existingIDs: Set(oldPosts.map(Self.officialID)), id: Self.officialID)
                posts = oldPosts + added
                hasMore = !added.isEmpty
            }
            usingMirror = loadMirror
            cursor.commit(page: page)
            paginationFailed = false
            if refresh { errorText = nil }
        } catch {
            guard !Task.isCancelled, requests.isCurrent(generation) else { return }
            if refresh {
                errorText = error.localizedDescription
            } else {
                paginationFailed = true
            }
        }
    }

    private static func officialID(_ post: Tieba_PostInfoList) -> String {
        "\(post.threadID)/\(post.postID)/\(post.createTime)"
    }

    private static func mirrorID(_ reply: UserReplyItem) -> [String] {
        if let cid = reply.cid, !cid.isEmpty, cid != "0" {
            return [reply.threadId ?? "", cid]
        }
        return [reply.threadId ?? "", reply.postId ?? "", String(reply.createTime ?? 0), reply.content ?? ""]
    }
}
