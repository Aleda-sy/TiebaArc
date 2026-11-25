import SwiftUI

/// Each category retains its own list, scroll position, and request cursor.
@MainActor
struct NotificationsView: View {
    @Binding var path: NavigationPath
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab: MessageTab = .reply

    fileprivate enum MessageTab: String, CaseIterable, Hashable {
        case reply = "回复我的"
        case at = "@我的"
        case agree = "赞我的"
    }

    private var selection: Binding<MessageTab> {
        Binding(get: { tab }, set: { value in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { tab = value }
        })
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if appState.isLoggedIn {
                    TabView(selection: selection) {
                        ForEach(MessageTab.allCases, id: \.self) { category in
                            NotificationFeed(category: category) { route in path.append(route) }
                                .tag(category)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                } else {
                    UnavailableView(title: "未登录", systemImage: "person.crop.circle.badge.exclamationmark",
                                    description: "登录后可查看回复、@ 与点赞消息")
                }
            }
            .background(CommunityDesign.background)
            .navigationTitle("通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if appState.isLoggedIn {
                        Picker("通知类型", selection: selection) {
                            ForEach(MessageTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 280)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: AppRoute.search) {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("搜索")
                }
            }
            .navigationDestination(for: AppRoute.self) { RouteView(route: $0) }
            .onAppear { NotifyBadge.shared.count = 0 }
            .onChange(of: appState.account?.uid) { _, _ in path = NavigationPath() }
        }
    }
}

@MainActor
private struct NotificationFeed: View {
    let category: NotificationsView.MessageTab
    let open: (AppRoute) -> Void
    @EnvironmentObject private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var blocker = BlockManager.shared
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var items: [MessageListResponse.MessageInfo] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var displayedUID: String?
    @State private var cursor = QueryPageCursor<String>()
    @State private var isLoadingMore = false
    @State private var paginationFailed = false
    @State private var requestGeneration = RequestGeneration()

    private var uid: String? { appState.isLoggedIn ? appState.account?.uid : nil }

    var body: some View {
        List {
            if let errorText, !items.isEmpty {
                Button {
                    Task { await load() }
                } label: {
                    Label("刷新失败，轻点重试：\(errorText)", systemImage: "arrow.clockwise")
                        .font(.footnote)
                }
            }
            ForEach(items, id: \.offsetKey) { item in
                if isBlocked(item) {
                    if !prefs.hideBlockedContent { BlockedContentRow() }
                } else {
                    messageRow(item)
                        .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                        .listRowSeparatorTint(Color(.separator).opacity(0.5))
                        .listRowBackground(CommunityDesign.surface)
                }
            }
            if !isLoading, let uid, let next = cursor.nextPage(for: uid) {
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
        .scrollContentBackground(.hidden)
        .background(CommunityDesign.background)
        .floatingScrollEdge([.top, .bottom])
        .overlay {
            if isLoading && items.isEmpty {
                ProgressView("正在加载通知")
                    .transition(.opacity)
            } else if let errorText, items.isEmpty {
                UnavailableView(title: "加载失败", systemImage: "wifi.exclamationmark", description: errorText,
                                retry: { Task { await load() } })
                    .transition(.opacity)
            } else if items.isEmpty {
                UnavailableView(title: "暂无消息", systemImage: "bell",
                                retry: { Task { await load() } })
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: items.isEmpty)
        .animation(CommunityDesign.animation(reduceMotion: reduceMotion), value: isLoading && items.isEmpty)
        .refreshable { await load() }
        .task(id: uid) {
            if displayedUID != uid || items.isEmpty { await load() }
        }
    }

    private func messageRow(_ item: MessageListResponse.MessageInfo) -> some View {
        Button {
            if let tid = item.thread_id?.value, tid != 0 {
                open(.thread(id: tid, title: item.title ?? item.fname ?? "帖子", forumId: 0))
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
                        CommunityBadge(title: fname)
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
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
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

    private func load(reset: Bool = true) async {
        guard !Task.isCancelled else { return }
        guard let requestedUID = uid else {
            _ = requestGeneration.begin()
            items = []
            displayedUID = nil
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
            guard !isLoading, !isLoadingMore, displayedUID == requestedUID,
                  let next = cursor.nextPage(for: requestedUID) else { return }
            page = next
            isLoadingMore = true
        }
        let generation = requestGeneration.begin()
        if displayedUID != requestedUID {
            items = []
            cursor = QueryPageCursor()
            displayedUID = requestedUID
        }
        defer {
            if requestGeneration.isCurrent(generation) {
                isLoading = false
                isLoadingMore = false
            }
        }
        do {
            let response: MessageListResponse
            switch category {
            case .reply: response = try await TiebaWriteEndpoints.replyMe(page: page)
            case .at: response = try await TiebaWriteEndpoints.atMe(page: page)
            case .agree: response = try await TiebaWriteEndpoints.agreeMe(page: page)
            }
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), uid == requestedUID else { return }
            let incoming: [MessageListResponse.MessageInfo]
            switch category {
            case .reply: incoming = response.reply_list ?? []
            case .at: incoming = response.at_list ?? []
            case .agree: incoming = response.reply_list ?? response.at_list ?? []
            }
            if reset { items = [] }
            items += uniqueItems(incoming, existingIDs: Set(items.map(\.offsetKey)), id: \.offsetKey)
            cursor.commit(query: requestedUID, page: max(1, page), hasMore: response.page?.has_more?.value == 1)
            paginationFailed = false
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), uid == requestedUID else { return }
            if reset { errorText = error.localizedDescription } else { paginationFailed = true }
        }
    }
}

private extension MessageListResponse.MessageInfo {
    var offsetKey: String {
        "\(thread_id?.value ?? 0)-\(post_id?.value ?? 0)-\(time?.value ?? 0)-\(replyer?.id?.value ?? 0)"
    }
}
