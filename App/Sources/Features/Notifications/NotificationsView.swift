import SwiftUI

@MainActor
struct NotificationsView: View {
    @Environment(\.openTiebaRoute) private var openRoute
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject private var blocker = BlockManager.shared
    @Bindable private var prefs = AppPreferences.shared
    @StateObject private var inbox = NotificationInbox()
    @State private var tab: MessageTab = .reply

    fileprivate enum MessageTab: String, CaseIterable, Hashable {
        case reply = "回复我的"
        case at = "@我的"
        case agree = "赞我的"
    }

    private struct Query: Hashable {
        let uid: String?
        let category: MessageTab
    }

    private struct PageRequest: Hashable {
        let query: Query
        let page: Int
    }

    private var uid: String? { appState.isLoggedIn ? appState.account?.uid : nil }

    private var selection: Binding<MessageTab> {
        Binding(get: { tab }, set: { value in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { tab = value }
        })
    }

    var body: some View {
            Group {
                if let uid {
                    feed(inbox.feed(for: tab, uid: uid), category: tab, uid: uid)
                } else {
                    UnavailableView(title: "未登录", systemImage: "person.crop.circle.badge.exclamationmark",
                                    description: "登录后可查看回复、@ 与点赞消息")
                }
            }
            .background(Color(.systemBackground))
            .navigationTitle(horizontalSizeClass == .regular ? "" : "通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: horizontalSizeClass == .regular ? .topBarLeading : .principal) {
                    if appState.isLoggedIn {
                        Picker("通知类型", selection: selection) {
                            ForEach(MessageTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 280)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    TiebaRouteLink(value: AppRoute.search) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .accessibilityLabel("搜索")
                }
            }
            .task(id: Query(uid: uid, category: tab)) {
                await inbox.loadIfNeeded(category: tab, uid: uid)
            }
            .onAppear { NotifyBadge.shared.count = 0 }
            .onChange(of: uid) { _, value in
                inbox.prepare(uid: value)
            }
    }

    private func feed(_ state: NotificationInbox.Feed, category: MessageTab, uid: String) -> some View {
        RootTabScrollView(tab: 2, isRefreshing: state.isLoading || state.isLoadingMore,
                          onRefresh: { await inbox.load(category: category, uid: uid) }) {
            LazyVStack(spacing: 0) {
                if state.isLoading && state.items.isEmpty {
                    ProgressView("正在加载通知")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 96)
                } else if let error = state.errorText, state.items.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark", description: error,
                                    retry: { Task { await inbox.load(category: category, uid: uid) } })
                        .padding(.vertical, 48)
                } else if state.hasLoaded && state.items.isEmpty {
                    UnavailableView(title: "暂无消息", systemImage: "bell",
                                    retry: { Task { await inbox.load(category: category, uid: uid) } })
                        .padding(.vertical, 48)
                }
                if let error = state.errorText, !state.items.isEmpty {
                    Button {
                        Task { await inbox.load(category: category, uid: uid) }
                    } label: {
                        Label("刷新失败，轻点重试：\(error)", systemImage: "arrow.clockwise")
                            .font(.footnote)
                    }
                    .padding(16)
                }
                ForEach(state.items, id: \.offsetKey) { item in
                    VStack(spacing: 0) {
                        if isBlocked(item) {
                            if !prefs.hideBlockedContent { BlockedContentRow() }
                        } else {
                            messageRow(item)
                                .padding(16)
                            Divider().padding(.leading, 68)
                        }
                    }
                    .id(item.offsetKey)
                }
                if !state.isLoading, let next = state.cursor.nextPage(for: uid) {
                    if state.paginationFailed {
                        Button("加载下一页失败，重试") {
                            Task { await inbox.load(category: category, uid: uid, reset: false) }
                        }
                        .disabled(state.isLoadingMore)
                        .padding(16)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(16)
                            .task(id: PageRequest(query: Query(uid: uid, category: category), page: next)) {
                                await inbox.load(category: category, uid: uid, reset: false)
                            }
                    }
                }
            }
            .scrollTargetLayout()
            .adaptiveReadingWidth()
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .scrollPosition(id: Binding(
            get: { inbox.scrollAnchor(for: category) },
            set: { inbox.setScrollAnchor($0, for: category) }))
        .id(category)
        .background(Color(.systemBackground))
        .floatingScrollEdge(.vertical)
        .refreshable { await inbox.load(category: category, uid: uid) }
    }

    private func messageRow(_ item: MessageListResponse.MessageInfo) -> some View {
        Button {
            if let tid = item.thread_id?.value, tid != 0 {
                openRoute(.thread(id: tid, title: item.title ?? item.fname ?? "帖子", forumId: 0))
            }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                AvatarView(url: Tieba_ThreadInfo.portraitURL(item.replyer?.portrait ?? ""), size: 40)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(authorName(item))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(relativeTime(fromUnixSeconds: item.time?.value ?? 0))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .fixedSize()
                    }
                    if let fname = item.fname, !fname.isEmpty {
                        CommunityBadge(title: forumDisplayName(fname))
                    }
                    if let content = item.content, !content.isEmpty {
                        EmoticonText(text: content, font: .body, pointSize: 17, lineLimit: 5)
                            .lineSpacing(4)
                    }
                    if let title = item.title, !title.isEmpty {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "text.quote")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                            EmoticonText(text: title, font: .footnote, pointSize: 13,
                                         color: .secondary, lineLimit: 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func authorName(_ item: MessageListResponse.MessageInfo) -> String {
        [item.replyer?.name_show, item.replyer?.name]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? "贴吧用户"
    }

    private func isBlocked(_ item: MessageListResponse.MessageInfo) -> Bool {
        let name = item.replyer?.name
        return blocker.shouldBlock(content: item.content ?? "") || blocker.shouldBlock(
            userId: item.replyer?.id?.value ?? 0,
            userName: name?.isEmpty == false ? name : item.replyer?.name_show)
    }
}

@MainActor
private final class NotificationInbox: ObservableObject {
    typealias Category = NotificationsView.MessageTab

    struct Feed {
        var items: [MessageListResponse.MessageInfo] = []
        var cursor = QueryPageCursor<String>()
        var isLoading = false
        var isLoadingMore = false
        var errorText: String?
        var paginationFailed = false
        var hasLoaded = false
        var needsRevalidation = true
    }

    @Published private var feeds: [Category: Feed] = [:]
    @Published private var scrollAnchors: [Category: String] = [:]
    private var uid: String?
    private var generations: [Category: UInt64] = [:]

    func prepare(uid: String?) {
        guard self.uid != uid else { return }
        self.uid = uid
        feeds = [:]
        scrollAnchors = [:]
        for category in Category.allCases {
            generations[category] = (generations[category] ?? 0) &+ 1
        }
    }

    func feed(for category: Category, uid: String) -> Feed {
        self.uid == uid ? feeds[category, default: Feed()] : Feed()
    }

    func scrollAnchor(for category: Category) -> String? { scrollAnchors[category] }

    func setScrollAnchor(_ value: String?, for category: Category) {
        guard let value else { return }
        guard scrollAnchors[category] != value else { return }
        scrollAnchors[category] = value
    }

    func loadIfNeeded(category: Category, uid: String?) async {
        guard !Task.isCancelled, ActiveAccount.snapshot()?.uid == uid else { return }
        prepare(uid: uid)
        guard let uid else { return }
        let state = feeds[category, default: Feed()]
        guard !state.hasLoaded || state.needsRevalidation else { return }
        let generation = generations[category] ?? 0
        let cache = TabSnapshotStore.shared
        var snapshot = cache.cachedData(uid: uid, scope: category.snapshotScope)
        if snapshot == nil { snapshot = await cache.restoreData(uid: uid, scope: category.snapshotScope) }
        guard !Task.isCancelled, self.uid == uid, ActiveAccount.snapshot()?.uid == uid,
              (generations[category] ?? 0) == generation else { return }
        if let snapshot,
           let page = try? JSONDecoder().decode(NotificationPageSnapshot.self, from: snapshot.payload),
           let messages = page.items {
            update(category) {
                $0.items = messages
                $0.cursor.commit(query: uid, page: 1, hasMore: page.hasMore)
                $0.hasLoaded = true
            }
        }
        await load(category: category, uid: uid)
    }

    func load(category: Category, uid requestedUID: String, reset: Bool = true) async {
        guard !Task.isCancelled, uid == requestedUID, ActiveAccount.snapshot()?.uid == requestedUID else { return }
        let state = feeds[category, default: Feed()]
        let page: Int
        if reset {
            page = 0
        } else {
            guard !state.isLoading, !state.isLoadingMore,
                  let next = state.cursor.nextPage(for: requestedUID) else { return }
            page = next
        }
        let generation = (generations[category] ?? 0) &+ 1
        generations[category] = generation
        update(category) {
            $0.isLoading = reset
            $0.isLoadingMore = !reset
            $0.errorText = reset ? nil : $0.errorText
            $0.paginationFailed = false
        }
        defer {
            if uid == requestedUID, generations[category] == generation {
                update(category) {
                    $0.isLoading = false
                    $0.isLoadingMore = false
                }
            }
        }
        func isCurrent() -> Bool {
            !Task.isCancelled && uid == requestedUID && generations[category] == generation
                && ActiveAccount.snapshot()?.uid == requestedUID
        }
        do {
            let response: MessageListResponse
            switch category {
            case .reply: response = try await TiebaWriteEndpoints.replyMe(page: page)
            case .at: response = try await TiebaWriteEndpoints.atMe(page: page)
            case .agree: response = try await TiebaWriteEndpoints.agreeMe(page: page)
            }
            guard isCurrent() else { return }
            let incoming: [MessageListResponse.MessageInfo]
            switch category {
            case .reply: incoming = response.reply_list ?? []
            case .at: incoming = response.at_list ?? []
            case .agree: incoming = response.reply_list ?? response.at_list ?? []
            }
            update(category) {
                if reset { $0.items = [] }
                $0.items += uniqueItems(incoming, existingIDs: Set($0.items.map(\.offsetKey)), id: \.offsetKey)
                $0.cursor.commit(query: requestedUID, page: max(1, page), hasMore: response.page?.has_more?.value == 1)
                $0.hasLoaded = true
                $0.needsRevalidation = false
                $0.errorText = nil
                $0.paginationFailed = false
            }
            if reset,
               let snapshot = try? JSONEncoder().encode(NotificationPageSnapshot(
                items: incoming, hasMore: response.page?.has_more?.value == 1)) {
                await TabSnapshotStore.shared.saveData(snapshot, uid: requestedUID, scope: category.snapshotScope)
            }
        } catch {
            guard isCurrent() else { return }
            update(category) {
                if reset { $0.errorText = error.localizedDescription }
                else { $0.paginationFailed = true }
            }
        }
    }

    private func update(_ category: Category, _ change: (inout Feed) -> Void) {
        var value = feeds[category, default: Feed()]
        change(&value)
        feeds[category] = value
    }
}

private extension NotificationsView.MessageTab {
    var snapshotScope: TabSnapshotCache.Scope {
        switch self {
        case .reply: return .notificationReply
        case .at: return .notificationAt
        case .agree: return .notificationAgree
        }
    }
}

/// A bounded page of display fields, independent of account/login response models.
struct NotificationPageSnapshot: Codable {
    struct User: Codable {
        let id: Int64?
        let name: String?
        let name_show: String?
        let portrait: String?

        init(_ user: MessageListResponse.Replyer) {
            id = user.id?.value
            name = user.name
            name_show = user.name_show
            portrait = user.portrait
        }
    }

    struct Message: Codable {
        let title: String?
        let content: String?
        let quote_content: String?
        let thread_id: Int64?
        let post_id: Int64?
        let time: Int64?
        let fname: String?
        let unread: Int64?
        let is_floor: Int64?
        let replyer: User?
        let quote_user: User?

        init(_ item: MessageListResponse.MessageInfo) {
            title = item.title
            content = item.content
            quote_content = item.quote_content
            thread_id = item.thread_id?.value
            post_id = item.post_id?.value
            time = item.time?.value
            fname = item.fname
            unread = item.unread?.value
            is_floor = item.is_floor?.value
            replyer = item.replyer.map(User.init)
            quote_user = item.quote_user.map(User.init)
        }
    }

    let messages: [Message]
    let hasMore: Bool

    init(items: [MessageListResponse.MessageInfo], hasMore: Bool) {
        let unique = uniqueItems(items, existingIDs: Set<String>(), id: \.offsetKey)
        messages = unique.prefix(100).map(Message.init)
        self.hasMore = hasMore
    }

    var items: [MessageListResponse.MessageInfo]? {
        guard let data = try? JSONEncoder().encode(messages) else { return nil }
        return try? JSONDecoder().decode([MessageListResponse.MessageInfo].self, from: data)
    }
}

private extension MessageListResponse.MessageInfo {
    var offsetKey: String {
        "\(thread_id?.value ?? 0)-\(post_id?.value ?? 0)-\(time?.value ?? 0)-\(replyer?.id?.value ?? 0)"
    }
}
