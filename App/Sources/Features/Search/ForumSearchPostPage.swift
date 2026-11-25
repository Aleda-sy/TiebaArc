import SwiftUI

/// 词流布局：标签式搜索历史（点击搜索、长按删除）
struct FlowWordList: View {
    let words: [String]
    var onTap: (String) -> Void
    var onDelete: ((String) -> Void)?

    var body: some View {
        var width: CGFloat = 0
        var height: CGFloat = 0
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(words, id: \.self) { word in
                    Text(word)
                        .font(.footnote)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(.systemGray6), in: Capsule())
                        .onTapGesture { onTap(word) }
                        .contextMenu {
                            if let onDelete {
                                Button(role: .destructive) {
                                    onDelete(word)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                        .alignmentGuide(.leading) { d in
                            if abs(width - d.width) > geo.size.width {
                                width = 0
                                height -= d.height + 8
                            }
                            let result = width
                            if word == words.last {
                                width = 0
                            } else {
                                width -= d.width + 8
                            }
                            return result
                        }
                        .alignmentGuide(.top) { _ in
                            let result = height
                            if word == words.last { height = 0 }
                            return result
                        }
                }
            }
        }
        .frame(height: CGFloat((words.count / 4 + 1)) * 36)
        .padding(.horizontal, 16)
    }
}

/// 吧内搜索（对应 Android `ForumSearchPostPage`）：
/// hybrid `/mo/q/search/thread` + fname 限定吧名；
/// 筛选（全部/仅主题 → tt 2/1）+ 排序（按时间=1 / 按相关=2）+ 搜索历史
@MainActor
struct ForumSearchPostPage: View {
    let forumName: String

    @State private var keyword = ""
    @State private var isSearching = false
    @State private var errorText: String?
    @State private var results: [WebSearchThreadResponse.Thread] = []
    @State private var history: [String] = []
    /// Android ForumSearchPostFilterType：ALL=2 / ONLY_THREAD=1
    @State private var filterType = 2
    /// Android sortType：1=时间倒序 / 2=相关
    @State private var sortType = 1
    @State private var isLoadingMore = false
    @State private var paginationFailed = false
    @State private var submittedWord = ""
    @State private var cursor = QueryPageCursor<Query>()
    @State private var requestGeneration = RequestGeneration()

    private struct Query: Equatable {
        let word: String
        let sort: Int
        let filter: Int
    }

    private var query: Query? {
        submittedWord.isEmpty ? nil : Query(word: submittedWord, sort: sortType, filter: filterType)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            filterBar
            content
        }
        .navigationTitle("\(forumName) 吧内搜索")
        .navigationBarTitleDisplayMode(.inline)
        .bottomBarHidden()
        .onAppear { history = SearchStore.all() }
        .task(id: query) { await search() }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("在 \(forumName) 吧内搜索", text: $keyword)
                .textFieldStyle(.plain)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { submit() }
            if !keyword.isEmpty {
                Button { keyword = ""; submittedWord = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
        .background(Color(.systemGray6), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var filterBar: some View {
        HStack(spacing: 12) {
            Menu {
                Picker("筛选", selection: $filterType) {
                    Text("全部").tag(2)
                    Text("仅主题").tag(1)
                }
            } label: {
                Label(filterType == 2 ? "全部" : "仅主题", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.footnote)
            }
            Menu {
                Picker("排序", selection: $sortType) {
                    Text("按时间").tag(1)
                    Text("按相关").tag(2)
                }
            } label: {
                Label(sortType == 1 ? "按时间" : "按相关", systemImage: "arrow.up.arrow.down")
                    .font(.footnote)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var content: some View {
        if query == nil {
            ScrollView {
                historySection
                UnavailableView(title: "搜索本吧帖子", systemImage: "text.magnifyingglass")
            }
        } else if let errorText, results.isEmpty || cursor.query != query {
            UnavailableView(title: "搜索失败", systemImage: "magnifyingglass", description: errorText,
                            retry: { Task { await search() } })
        } else if cursor.query != query || (isSearching && results.isEmpty) {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
            ScrollView {
                historySection
                UnavailableView(title: "没有找到相关帖子", systemImage: "magnifyingglass")
            }
            .refreshable { await search() }
        } else {
            resultListView
        }
    }

    private var resultListView: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if errorText != nil {
                    Button("刷新失败，重试") { Task { await search() } }.padding(12)
                }
                ForEach(Array(results.enumerated()), id: \.offset) { _, t in
                    NavigationLink(value: AppRoute.thread(
                        id: Int64(t.tid?.value ?? "0") ?? 0,
                        title: t.title ?? "",
                        forumId: Int64(t.forum_id?.value ?? "0") ?? 0)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.title ?? "").font(.subheadline.weight(.medium)).lineLimit(2)
                            if let c = t.content, !c.isEmpty {
                                Text(c).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            HStack(spacing: 8) {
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
                if !isSearching, let query, let next = cursor.nextPage(for: query) {
                    if paginationFailed {
                        Button("加载下一页失败，重试") { Task { await loadMore() } }
                            .font(.footnote).padding(16).disabled(isLoadingMore)
                    } else {
                        ProgressView().padding(.vertical, 16)
                            .task(id: next) { await loadMore() }
                    }
                }
            }
        }
        .refreshable { await search() }
    }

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
                FlowWordList(words: history) { word in
                    keyword = word
                    submit()
                } onDelete: { word in
                    SearchStore.remove(word)
                    history = SearchStore.all()
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func submit() {
        let word = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        SearchStore.add(word)
        history = SearchStore.all()
        if word == submittedWord {
            Task { await search() }
        } else {
            submittedWord = word
        }
    }

    private func search() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        isLoadingMore = false
        paginationFailed = false
        errorText = nil
        guard let query else {
            isSearching = false
            results = []
            cursor = QueryPageCursor()
            return
        }
        isSearching = true
        defer {
            if requestGeneration.isCurrent(generation) { isSearching = false }
        }
        do {
            let response = try await fetch(query, page: 1)
            guard canCommit(query, generation) else { return }
            results = response?.post_list ?? []
            cursor.commit(query: query, page: 1, hasMore: response?.canLoadMore == true)
        } catch {
            guard canCommit(query, generation) else { return }
            errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !Task.isCancelled, !isSearching, !isLoadingMore, let query,
              let next = cursor.nextPage(for: query) else { return }
        let generation = requestGeneration.begin()
        isLoadingMore = true
        defer {
            if requestGeneration.isCurrent(generation) { isLoadingMore = false }
        }
        do {
            let response = try await fetch(query, page: next)
            guard canCommit(query, generation) else { return }
            results += response?.post_list ?? []
            cursor.commit(query: query, page: next, hasMore: response?.canLoadMore == true)
            paginationFailed = false
        } catch {
            guard canCommit(query, generation) else { return }
            paginationFailed = true
        }
    }

    private func fetch(_ query: Query, page: Int) async throws -> WebSearchThreadResponse.Data? {
        try await TiebaJSONClient.shared.searchThread(
            keyword: query.word, page: page, sort: query.sort,
            filterTT: query.filter, forumName: forumName).data
    }

    private func canCommit(_ query: Query, _ generation: UInt64) -> Bool {
        !Task.isCancelled && self.query == query && requestGeneration.isCurrent(generation)
    }
}
