import Foundation

/// Server-provided forum categories that are safe to render as in-page tabs.
struct ForumCategory: Hashable, Identifiable {
    struct SortOption: Hashable, Identifiable {
        let text: String
        let sourceID: Int32

        var id: Int32 { sourceID }
    }

    let id: Int32
    let name: String
    let type: Int32
    let isDefault: Bool
    let sortOptions: [SortOption]

    /// The protocol default is used when the server does not expose a sort menu.
    var initialSort: Int32 { sortOptions.first?.sourceID ?? 0 }
}

enum ForumCategoryPolicy {
    /// Android only exposes general tabs using this server tab type as forum categories.
    static let supportedTabType: Int32 = 15

    static func categories(from tabs: [Tieba_FrsTabInfo]) -> [ForumCategory] {
        let mapped: [ForumCategory] = tabs.compactMap { tab in
            let name = tab.tabName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard tab.isGeneralTab == 1, tab.tabType == supportedTabType, !name.isEmpty else {
                return nil
            }
            return ForumCategory(
                id: tab.tabID,
                name: name,
                type: tab.tabType,
                isDefault: tab.isDefault == 1,
                sortOptions: tab.sortMenu.compactMap { option in
                    let text = option.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return nil }
                    return ForumCategory.SortOption(text: text, sourceID: option.sourceID)
                }
            )
        }
        return mapped.reduce(into: [ForumCategory]()) { result, category in
            guard !result.contains(where: { $0.id == category.id }) else { return }
            result.append(category)
        }
    }

    /// A paged or cached forum response may omit `nav_tab_info` entirely. Only an
    /// explicitly present field is authoritative enough to replace known tabs.
    static func updatedCategories(current: [ForumCategory],
                                  responseHasTabs: Bool,
                                  tabs: [Tieba_FrsTabInfo]) -> [ForumCategory] {
        responseHasTabs ? categories(from: tabs) : current
    }
}

struct ForumCategoryQuery: Hashable {
    let accountUID: String
    let forumID: Int64
    let categoryID: Int32
    let sort: Int32
}

/// One category stream owns its list, pagination cursor and request generation.
@MainActor
@Observable
final class ForumCategoryFeedState {
    private(set) var threads: [Tieba_ThreadInfo] = []
    private(set) var lastThreadID: Int64 = 0
    private(set) var activeQuery: ForumCategoryQuery?
    private(set) var cursor = QueryPageCursor<ForumCategoryQuery>()
    var requests = RequestGeneration()
    private(set) var hasRevalidated = false
    var isLoading = false
    var isLoadingMore = false
    var errorText: String?
    var paginationError: String?

    func prepare(query: ForumCategoryQuery) {
        guard activeQuery != query else { return }
        _ = requests.begin()
        threads = []
        lastThreadID = 0
        activeQuery = query
        cursor = QueryPageCursor()
        isLoading = false
        isLoadingMore = false
        errorText = nil
        paginationError = nil
        hasRevalidated = false
    }

    func install(_ response: Tieba_GeneralTabList_GeneralTabListResponseData,
                 page: Int, query: ForumCategoryQuery, refreshing: Bool) {
        guard activeQuery == query else { return }
        var incoming = response.generalList.filter { !$0.isLive }
        incoming.resolveAuthors(AuthorResolver.map(response.userList))
        if refreshing { threads = [] }
        threads += uniqueItems(incoming, existingIDs: Set(threads.map(\.tid)), id: \.tid)
        lastThreadID = response.generalList.last?.id ?? lastThreadID
        cursor.commit(query: query, page: page, hasMore: response.hasMore_p != 0)
        if refreshing { hasRevalidated = true }
    }

    /// A refresh always starts from the first page. Only pagination may carry
    /// the last server thread ID as its continuation anchor.
    func paginationAnchor(refreshing: Bool) -> Int64 {
        refreshing ? 0 : lastThreadID
    }
}
