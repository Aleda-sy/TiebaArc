import Foundation

/// Response-time partitioning keeps pinned rows out of the full-size reading feed.
struct ForumFeedSnapshot {
    private(set) var pinned: [Tieba_ThreadInfo] = []
    private(set) var regular: [Tieba_ThreadInfo] = []

    var isEmpty: Bool { pinned.isEmpty && regular.isEmpty }

    mutating func commit(_ incoming: [Tieba_ThreadInfo], refreshing: Bool, sort: Int = 0) {
        let previous = refreshing ? [] : pinned + regular
        let merged = previous + uniqueItems(incoming, existingIDs: Set(previous.map(\.tid)), id: \.tid)
        pinned = merged.filter(\.isTopThread)
        let ordinary = merged.filter { !$0.isTopThread }
        regular = sort == 1 ? Self.createdTimeOrdered(ordinary) : ordinary
    }

    func visiblePinned(expanded: Bool) -> ArraySlice<Tieba_ThreadInfo> {
        pinned.prefix(expanded ? pinned.count : 2)
    }

    private static func createdTimeOrdered(_ threads: [Tieba_ThreadInfo]) -> [Tieba_ThreadInfo] {
        threads.enumerated().sorted { left, right in
            let leftTime = Int64(left.element.createTime)
            let rightTime = Int64(right.element.createTime)
            if (leftTime > 0) != (rightTime > 0) { return leftTime > 0 }
            if leftTime != rightTime { return leftTime > rightTime }
            return left.offset < right.offset
        }.map(\.element)
    }
}

enum ForumMetadata {
    /// Paged and category responses can omit identity fields; keep a known identity.
    static func merging(_ incoming: Tieba_FrsPage_ForumInfo,
                        with previous: Tieba_FrsPage_ForumInfo?) -> Tieba_FrsPage_ForumInfo {
        guard let previous, incoming.id == 0 || previous.id == incoming.id else { return incoming }
        var merged = incoming
        if merged.id == 0 { merged.id = previous.id }
        if merged.name.isEmpty { merged.name = previous.name }
        if merged.avatar.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { merged.avatar = previous.avatar }
        if merged.slogan.isEmpty { merged.slogan = previous.slogan }
        return merged
    }
}
