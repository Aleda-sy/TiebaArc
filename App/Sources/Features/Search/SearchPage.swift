import SwiftUI

/// 搜索页（对应 Android `SearchPage` + 三个结果子页）：
/// 帖子（hybrid `/mo/q/search/thread`）、吧（`/mo/q/search/forum`）、用户（`/mo/q/search/user`）；
/// 搜索联想走 proto `searchSug`。依赖外层 NavigationStack（由发现页 toolbar push 进入）。
@MainActor
struct SearchPage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openTiebaRoute) private var openRoute
    @State private var showOpenLink = false
    @State private var keyword = ""
    @State private var scope: Scope = .thread
    @State private var suggestions: [String] = []
    @State private var isSearching = false
    @State private var errorText: String?
    @State private var requestGeneration = RequestGeneration()
    @State private var displayedQuery: Query?
    @State private var cursor = QueryPageCursor<Query>()
    @State private var isLoadingMore = false
    @State private var paginationFailed = false

    // 搜索历史（Android SearchPage：可清空/删除）
    @State private var history: [String] = []
    @State private var historyExpanded = false
    // 贴子排序（Android SearchThreadSortType：2 相关 / 5 最新 / 0 最旧）
    @State private var threadSort = 2

    // 三类结果
    @State private var threadResults: [WebSearchThreadResponse.Thread] = []
    @State private var forumResults: [WebSearchForumResponse.Forum] = []
    @State private var userResults: [WebSearchUserResponse.User] = []
    @State private var lastQuery = ""
    @State private var completedQueries: [Scope: Query] = [:]
    @State private var savedCursors: [Scope: QueryPageCursor<Query>] = [:]

    private var selectedScope: Binding<Scope> {
        Binding(get: { scope }, set: { value in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { scope = value }
        })
    }

    enum Scope: String, CaseIterable, Hashable {
        case thread = "帖子"
        case forum = "吧"
        case user = "用户"
    }

    private struct Query: Equatable {
        let word: String
        let scope: Scope
        let sort: Int
    }

    private var query: Query? {
        lastQuery.isEmpty ? nil : Query(word: lastQuery, scope: scope, sort: scope == .thread ? threadSort : 0)
    }

    private var suggestionQuery: Query {
        Query(word: keyword.trimmingCharacters(in: .whitespacesAndNewlines), scope: scope, sort: 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar.adaptiveReadingWidth()
            HStack {
                Button { showOpenLink = true } label: { Label("打开链接或帖号", systemImage: "link") }
                    .tint(.primary)
                Spacer()
                PasteButton(payloadType: String.self) { values in
                    if let route = values.lazy.compactMap(TiebaLinkParser.parse).first?.route { openRoute(route) }
                    else { showOpenLink = true }
                }
                .labelStyle(.titleOnly)
            }
            .font(.subheadline)
            .padding(.horizontal, 16).padding(.bottom, 8)
            .adaptiveReadingWidth()
            Picker("范围", selection: selectedScope) {
                ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            .adaptiveReadingWidth()

            content
        }
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color(.systemBackground).ignoresSafeArea())
        .task(id: query) { await search(useCache: true) }
        .task(id: suggestionQuery) { await loadSuggestions() }
        .onAppear { history = SearchStore.all() }
        .sheet(isPresented: $showOpenLink) { OpenLinkSheet(onOpen: openRoute) }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(scope == .user ? "搜索用户昵称或输入 UID" : "搜索\(scope.rawValue)", text: $keyword)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { submit() }
            if scope == .thread {
                // 贴子排序（Android：按相关/最新/最旧）
                Menu {
                    Picker("排序", selection: $threadSort) {
                        Text("按相关").tag(2)
                        Text("按最新").tag(5)
                        Text("按最旧").tag(0)
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down").foregroundStyle(.secondary)
                }
            }
            if !keyword.isEmpty {
                Button { clearAll() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 12))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    /// 搜索历史区（keyword 为空时显示）
    @ViewBuilder
    private var historySection: some View {
        if !history.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("搜索历史").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        SearchStore.clear()
                        history = []
                    } label: {
                        Image(systemName: "trash").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                let words = historyExpanded ? history : Array(history.prefix(6))
                FlowWordList(words: words) { word in
                    keyword = word
                    submit()
                } onDelete: { word in
                    SearchStore.remove(word)
                    history = SearchStore.all()
                }
                if history.count > 6 {
                    Button(historyExpanded ? "收起" : "展开全部") {
                        historyExpanded.toggle()
                    }
                    .font(.footnote)
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func clearAll() {
        _ = requestGeneration.begin()
        keyword = ""
        threadResults = []
        forumResults = []
        userResults = []
        suggestions = []
        lastQuery = ""
        displayedQuery = nil
        completedQueries = [:]
        savedCursors = [:]
        cursor = QueryPageCursor()
        isSearching = false
        isLoadingMore = false
        paginationFailed = false
        errorText = nil
    }

    private var content: some View {
        resultList(scope)
            .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: scope)
    }

    @ViewBuilder
    private var searchStatus: some View {
        if scope == .user, let uid = Int64(keyword.trimmingCharacters(in: .whitespacesAndNewlines)), uid > 0 {
            TiebaRouteLink(value: AppRoute.user(uid: uid)) {
                Label("查看 UID \(uid) 的个人主页", systemImage: "person.crop.circle.badge.magnifyingglass")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 14)
            }
        }
        if isSearching || (query != nil && displayedQuery != query) {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
        } else if let err = errorText, resultsEmpty {
            historySection
            UnavailableView(title: "搜索失败", systemImage: "magnifyingglass", description: err,
                            retry: { Task { await search() } })
        } else if !suggestions.isEmpty && resultsEmpty {
            ForEach(suggestions, id: \.self) { s in
                Button {
                    keyword = s
                    suggestions = []
                    submit()
                } label: {
                    Label(s, systemImage: "magnifyingglass")
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.vertical, 14)
                }
            }
        } else if resultsEmpty {
            historySection
            UnavailableView(title: query == nil ? "输入关键词开始搜索" : "未找到结果",
                            systemImage: "magnifyingglass")
        }
    }

    private var resultsEmpty: Bool {
        switch scope {
        case .thread: return threadResults.isEmpty
        case .forum: return forumResults.isEmpty
        case .user: return userResults.isEmpty
        }
    }

    @ViewBuilder
    private func resultList(_ resultScope: Scope) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                searchStatus
                if resultScope == scope, errorText != nil, !resultsEmpty {
                    Button("刷新失败，重试") { Task { await search() } }.padding(12)
                }
                switch resultScope {
                case .thread:
                    ForEach(Array(threadResults.enumerated()), id: \.offset) { _, t in
                        TiebaRouteLink(value: AppRoute.thread(
                            id: Int64(t.tid?.value ?? "0") ?? 0,
                            title: t.title ?? "",
                            forumId: Int64(t.forum_id?.value ?? "0") ?? 0)) {
                            VStack(alignment: .leading, spacing: 4) {
                                EmoticonText(text: t.title ?? "", font: .headline, pointSize: 17, lineLimit: 2)
                                if let c = t.content, !c.isEmpty {
                                    EmoticonText(text: c, font: .subheadline, pointSize: 15, color: .secondary, lineLimit: 3)
                                }
                                HStack(spacing: 8) {
                                    if let f = t.forum_name, !f.isEmpty {
                                        Text(forumDisplayName(f)).font(.caption2).foregroundStyle(.blue)
                                    }
                                    if let n = t.post_num?.value {
                                        Text("回复 \(n)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    if let l = t.like_num?.value {
                                        Text("赞 \(l)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 16)
                    }
                case .forum:
                    ForEach(Array(forumResults.enumerated()), id: \.offset) { _, f in
                        TiebaRouteLink(value: AppRoute.forum(f.forum_name ?? "")) {
                            HStack(spacing: 12) {
                                RemoteImage(url: URL(string: f.avatar ?? ""))
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(forumDisplayName(f.forum_name_show ?? "", fallback: forumDisplayName(f.forum_name ?? "")))
                                        .font(.subheadline.weight(.medium))
                                    if let s = f.slogan, !s.isEmpty {
                                        EmoticonText(text: s, font: .caption, pointSize: 12, color: .secondary, lineLimit: 1)
                                    }
                                    HStack(spacing: 8) {
                                        Text("关注 \(f.concern_num?.value ?? "0")")
                                        Text("帖子 \(f.post_num?.value ?? "0")")
                                    }
                                    .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 16)
                    }
                case .user:
                    ForEach(Array(userResults.enumerated()), id: \.offset) { _, u in
                        TiebaRouteLink(value: AppRoute.user(uid: Int64(u.id?.value ?? "0") ?? 0)) {
                            HStack(spacing: 12) {
                                AvatarView(url: Tieba_ThreadInfo.portraitURL(u.portrait ?? ""), size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(u.show_nickname ?? u.user_nickname ?? u.name ?? "")
                                        .font(.subheadline.weight(.medium))
                                    if let i = u.intro, !i.isEmpty {
                                        EmoticonText(text: i, font: .caption, pointSize: 12, color: .secondary, lineLimit: 1)
                                    }
                                    if let fans = u.fans_num?.value {
                                        Text("粉丝 \(fans)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider().padding(.leading, 16)
                    }
                }
                if !isSearching, resultScope == scope, let query, query.scope == .thread, let next = cursor.nextPage(for: query) {
                    if paginationFailed {
                        Button("加载下一页失败，重试") { Task { await loadMore() } }
                            .font(.footnote).padding(16).disabled(isLoadingMore)
                    } else {
                        ProgressView().padding(.vertical, 16)
                            .task(id: next) { await loadMore() }
                    }
                }
            }
            .adaptiveReadingWidth()
        }
        .background(Color(.systemBackground))
        .scrollBounceBehavior(.always, axes: .vertical)
        .floatingScrollEdge(.vertical)
        .refreshable { await search() }
    }

    /// 搜索联想（去抖 300ms）
    private func loadSuggestions() async {
        guard !Task.isCancelled else { return }
        let requested = suggestionQuery
        suggestions = []
        guard !requested.word.isEmpty, requested.word != lastQuery else { return }
        do {
            try await Task.sleep(nanoseconds: 300_000_000)
            let data = try await TiebaEndpoints.searchSug(
                client: .shared, keyword: requested.word, isForum: requested.scope == .forum)
            guard !Task.isCancelled, suggestionQuery == requested, requested.word != lastQuery else { return }
            suggestions = Array(data.list.prefix(10))
        } catch {
            // 联想失败不影响主搜索。
        }
    }

    private func submit() {
        let word = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        if scope != .user, let destination = TiebaLinkParser.parse(word) {
            openRoute(destination.route)
            return
        }
        suggestions = []
        SearchStore.add(word)
        history = SearchStore.all()
        if lastQuery == word {
            Task { await search() }
        } else {
            lastQuery = word
        }
    }

    private func search(useCache: Bool = false) async {
        guard !Task.isCancelled, let query else { return }
        let generation = requestGeneration.begin()
        if useCache, completedQueries[scope] == query {
            displayedQuery = query
            cursor = savedCursors[scope] ?? QueryPageCursor()
            errorText = nil
            isSearching = false
            isLoadingMore = false
            paginationFailed = false
            return
        }
        if displayedQuery != query {
            completedQueries[query.scope] = nil
            savedCursors[query.scope] = nil
            switch query.scope {
            case .thread: threadResults = []
            case .forum: forumResults = []
            case .user: userResults = []
            }
        }
        displayedQuery = query
        isLoadingMore = false
        paginationFailed = false
        isSearching = true
        defer {
            if requestGeneration.isCurrent(generation) { isSearching = false }
        }
        errorText = nil
        do {
            switch query.scope {
            case .thread:
                let resp = try await TiebaJSONClient.shared.searchThread(keyword: query.word, page: 1, sort: query.sort)
                guard canCommit(query, generation) else { return }
                threadResults = resp.data?.post_list ?? []
                cursor.commit(query: query, page: 1, hasMore: resp.data?.canLoadMore == true)
            case .forum:
                let resp = try await TiebaJSONClient.shared.searchForum(keyword: query.word)
                guard canCommit(query, generation) else { return }
                forumResults = resp.forums
            case .user:
                let resp = try await TiebaJSONClient.shared.searchUser(keyword: query.word)
                guard canCommit(query, generation) else { return }
                userResults = resp.users
            }
            completedQueries[query.scope] = query
            savedCursors[query.scope] = cursor
        } catch {
            guard canCommit(query, generation) else { return }
            errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !Task.isCancelled, !isSearching, !isLoadingMore, let query, query.scope == .thread,
              let next = cursor.nextPage(for: query) else { return }
        let generation = requestGeneration.begin()
        isLoadingMore = true
        defer {
            if requestGeneration.isCurrent(generation) { isLoadingMore = false }
        }
        do {
            let resp = try await TiebaJSONClient.shared.searchThread(keyword: query.word, page: next, sort: query.sort)
            guard canCommit(query, generation) else { return }
            threadResults += resp.data?.post_list ?? []
            cursor.commit(query: query, page: next, hasMore: resp.data?.canLoadMore == true)
            savedCursors[query.scope] = cursor
            paginationFailed = false
        } catch {
            guard canCommit(query, generation) else { return }
            paginationFailed = true
        }
    }

    private func canCommit(_ query: Query, _ generation: UInt64) -> Bool {
        !Task.isCancelled && self.query == query && requestGeneration.isCurrent(generation)
    }
}
