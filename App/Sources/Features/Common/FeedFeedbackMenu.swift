import Foundation

enum FeedFeedbackMenu {
    struct Item: Identifiable, Equatable {
        let id: UInt32
        let title: String
        let sourceIndex: Int
    }

    /// Android reasons are server-defined; retain the first original reason for submission.
    static func recommendationItems<Reason>(
        from reasons: [Reason],
        id: KeyPath<Reason, UInt32>,
        title: KeyPath<Reason, String>,
        forumName: String = "",
        authorNames: [String] = []
    ) -> [Item] {
        var seenIDs = Set<UInt32>()
        var seenTitles = Set<String>()
        let namedTargets = Set((authorNames + (forumName.isEmpty ? [] : [forumName, forumName + "吧"]))
            .map(normalized).filter { !$0.isEmpty })
        return reasons.enumerated().compactMap { index, reason in
            let rawTitle = reason[keyPath: title]
            let titleKey = normalized(rawTitle)
            guard !duplicatesBlockingAction(titleKey, namedTargets: namedTargets) else { return nil }
            let displayTitle = titleKey.isEmpty
                ? "不感兴趣"
                : rawTitle.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let key = normalized(displayTitle)
            let reasonID = reason[keyPath: id]
            guard !seenIDs.contains(reasonID), !seenTitles.contains(key) else { return nil }
            seenIDs.insert(reasonID)
            seenTitles.insert(key)
            return Item(id: reasonID, title: displayTitle, sourceIndex: index)
        }
    }

    private static func normalized(_ title: String) -> String {
        let separators = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        return title.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: separators).joined()
    }

    private static func duplicatesBlockingAction(_ title: String, namedTargets: Set<String>) -> Bool {
        let targets = ["贴吧", "该吧", "此吧", "本吧", "这个吧", "当前吧", "作者", "用户", "楼主", "此人", "这个人"]
        let actions = ["屏蔽", "拉黑", "不看", "不想看", "不再看", "不要看", "不想再看",
                       "不再推荐", "不要推荐", "不希望看到", "不感兴趣", "不喜欢"]
        if targets.contains(where: { title.contains($0) }) && actions.contains(where: { title.contains($0) }) {
            return true
        }
        // Live responses also name the forum/author directly, e.g. "屏蔽：蓝色星原旅谣吧".
        // Match complete actions, so a forum named "广告" does not hide "不喜欢广告软文".
        return namedTargets.contains { target in
            actions.contains { action in
                title == action + target || title == action + target + "的内容" ||
                title == action + "来自" + target + "的内容" || title == "对" + target + action
            }
        }
    }
}
