import SwiftUI

/// 通知页：回复我的 / @我的 / 赞我的
/// 对应 Android `ui/page/main/...` 的消息列表（NEW 通道 `/c/u/feed/*`）
@MainActor
struct NotificationsView: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject private var blocker = BlockManager.shared
    @ObservedObject private var prefs = AppPreferences.shared

    @State private var tab: Tab = .reply
    @State private var items: [MessageListResponse.MessageInfo] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var displayedQuery: Query?
    @State private var cursor = QueryPageCursor<Query>()
    @State private var isLoadingMore = false
    @State private var paginationFailed = false
    @State private var requestGeneration = RequestGeneration()
    @State private var path = NavigationPath()

    enum Tab: String, CaseIterable, Hashable {
        case reply = "回复我的"
        case at = "@我的"
        case agree = "赞我的"
    }

    private struct Query: Equatable {
        let uid: String
        let tab: Tab
    }

    private var query: Query? {
        guard appState.isLoggedIn, let uid = appState.account?.uid else { return nil }
        return Query(uid: uid, tab: tab)
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if query == nil {
                    loginPrompt
                } else if displayedQuery != query {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isLoading && items.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, items.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark", description: err,
                                    retry: { Task { await load() } })
                } else if items.isEmpty && query.flatMap({ cursor.nextPage(for: $0) }) == nil {
                    UnavailableView(title: "暂无消息", systemImage: "bell",
                                    retry: { Task { await load() } })
                } else {
                    List {
                        if errorText != nil {
                            Button("刷新失败，重试") { Task { await load() } }
                        }
                        ForEach(items, id: \.offsetKey) { item in
                            if isBlocked(item) {
                                if !prefs.hideBlockedContent { BlockedContentRow() }
                            } else {
                                messageRow(item)
                            }
                        }
                        if !isLoading, let query, let next = cursor.nextPage(for: query) {
                            if paginationFailed {
                                Button("加载下一页失败，重试") { Task { await load(reset: false) } }
                                    .disabled(isLoadingMore)
                            } else {
                                ProgressView().frame(maxWidth: .infinity).padding(8)
                                    .task(id: next) { await load(reset: false) }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable { await load() }
                }
            }
            .navigationTitle("通知")
            .navigationBarTitleDisplayMode(.inline)
            // 分类选择器放导航栏 principal 位（原 safeAreaInset 顶部叠加大段空隙，用户反馈 ???）
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if appState.isLoggedIn {
                        Picker("类型", selection: $tab) {
                            ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 260)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // 搜索入口（Android NotificationsPage.kt:139-145）
                    NavigationLink(value: AppRoute.search) {
                        Image(systemName: "magnifyingglass")
                    }
                }
            }
            .navigationDestination(for: AppRoute.self) { RouteView(route: $0) }
            .task(id: query) { await load() }
            .onAppear { NotifyBadge.shared.count = 0 } // 进入通知页视为已读
            .tabRootScrollBottomInset() // tab 根页：滚过底栏+边缘淡出
        }
    }

    private var loginPrompt: some View {
        UnavailableView(title: "未登录", systemImage: "person.crop.circle.badge.exclamationmark",
                        description: "登录后可查看回复、@ 与点赞消息")
    }

    @ViewBuilder
    private func messageRow(_ item: MessageListResponse.MessageInfo) -> some View {
        Button {
            if let tid = item.thread_id?.value, tid != 0 {
                path.append(AppRoute.thread(id: tid,
                                            title: item.title ?? item.fname ?? "帖子",
                                            forumId: 0))
            }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                AvatarView(url: portraitURL(item.replyer?.portrait), size: 36)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(item.replyer?.name_show ?? item.replyer?.name ?? "某用户")
                            .font(.subheadline.weight(.medium))
                        if let fname = item.fname, !fname.isEmpty {
                            Text(fname)
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.blue.opacity(0.12), in: Capsule())
                                .foregroundStyle(.blue)
                        }
                        Spacer()
                        Text(relativeTime(fromUnixSeconds: item.time?.value ?? 0))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if let title = item.title, !title.isEmpty {
                        Text(title).font(.footnote).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    if let content = item.content, !content.isEmpty {
                        Text(content).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func portraitURL(_ portrait: String?) -> URL? {
        guard let portrait, !portrait.isEmpty else { return nil }
        return Tieba_ThreadInfo.portraitURL(portrait)
    }

    private func isBlocked(_ item: MessageListResponse.MessageInfo) -> Bool {
        let name = item.replyer?.name
        return blocker.shouldBlock(content: item.content ?? "") || blocker.shouldBlock(
            userId: item.replyer?.id?.value ?? 0,
            userName: name?.isEmpty == false ? name : item.replyer?.name_show)
    }

    private func load(reset: Bool = true) async {
        guard !Task.isCancelled else { return }
        guard let requestedQuery = query else {
            _ = requestGeneration.begin()
            items = []
            displayedQuery = nil
            cursor = QueryPageCursor()
            errorText = nil
            isLoading = false
            isLoadingMore = false
            return
        }
        let page: Int
        if reset {
            page = 0
            errorText = nil
            paginationFailed = false
            isLoading = true
            isLoadingMore = false
        } else {
            guard !isLoading, !isLoadingMore, displayedQuery == requestedQuery,
                  let next = cursor.nextPage(for: requestedQuery) else { return }
            page = next
            isLoadingMore = true
        }
        let generation = requestGeneration.begin()
        if displayedQuery != requestedQuery {
            items = []
            cursor = QueryPageCursor()
            displayedQuery = requestedQuery
        }
        defer {
            if requestGeneration.isCurrent(generation) {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let resp: MessageListResponse
            switch requestedQuery.tab {
            case .reply: resp = try await TiebaWriteEndpoints.replyMe(page: page)
            case .at: resp = try await TiebaWriteEndpoints.atMe(page: page)
            case .agree: resp = try await TiebaWriteEndpoints.agreeMe(page: page)
            }
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), query == requestedQuery else { return }
            let incoming: [MessageListResponse.MessageInfo]
            switch requestedQuery.tab {
            case .reply: incoming = resp.reply_list ?? []
            case .at: incoming = resp.at_list ?? []
            case .agree: incoming = resp.reply_list ?? resp.at_list ?? []
            }
            if reset { items = [] }
            items += uniqueItems(incoming, existingIDs: Set(items.map(\.offsetKey)), id: \.offsetKey)
            cursor.commit(query: requestedQuery, page: max(1, page), hasMore: resp.page?.has_more?.value == 1)
            paginationFailed = false
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), query == requestedQuery else { return }
            if reset { errorText = error.localizedDescription } else { paginationFailed = true }
        }
    }
}

private extension MessageListResponse.MessageInfo {
    /// List 需要稳定 id：用 thread_id+post_id+time 拼一个
    var offsetKey: String {
        "\(thread_id?.value ?? 0)-\(post_id?.value ?? 0)-\(time?.value ?? 0)-\(replyer?.id?.value ?? 0)"
    }
}
