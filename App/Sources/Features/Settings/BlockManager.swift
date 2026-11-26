import Foundation
import Combine

/// 内容屏蔽（对应 Android `utils/BlockManager.kt` + Room `block` 表的 iOS 版）。
/// 1.8.4 只使用黑名单。保留旧版白名单数据，避免升级时静默删除。
@MainActor
final class BlockManager: ObservableObject {
    static let shared = BlockManager()

    struct Block: Codable, Identifiable, Equatable {
        var id: Int
        var category: Int       // 10=黑名单 11=白名单（对齐 Android Block）
        var type: Int           // 0=关键词 1=用户 2=本 Fork 本地贴吧屏蔽
        var keywords: [String]?
        var username: String?
        var uid: String?
        var isRegex: Bool
    }

    static let categoryBlackList = 10
    static let categoryWhiteList = 11
    static let typeKeyword = 0
    static let typeUser = 1
    static let typeForum = 2

    @Published private(set) var blocks: [Block] = [] {
        didSet { rebuildIndexes() }
    }
    private let key = "tieba.blocklist"

    private(set) var blackList: [Block] = []
    private(set) var whiteList: [Block] = []
    private var blockedUserIDs = Set<String>()
    private var blockedUsernames = Set<String>()
    private var blockedForumNames = Set<String>()
    private var keywords: [String] = []
    private var expressions: [NSRegularExpression] = []

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([Block].self, from: data) else { return }
        blocks = list
    }

    private func save() {
        if let data = try? JSONEncoder().encode(blocks) {
            defaults.set(data, forKey: key)
        }
    }

    private func rebuildIndexes() {
        blackList = []
        whiteList = []
        blockedUserIDs = []
        blockedUsernames = []
        blockedForumNames = []
        keywords = []
        expressions = []
        for block in blocks {
            if block.category == Self.categoryWhiteList { whiteList.append(block) }
            guard block.category == Self.categoryBlackList else { continue }
            blackList.append(block)
            switch block.type {
            case Self.typeUser where !block.isRegex:
                if let uid = block.uid { blockedUserIDs.insert(uid) }
                if let username = block.username { blockedUsernames.insert(username) }
            case Self.typeForum:
                blockedForumNames.formUnion(block.keywords ?? [])
            case Self.typeKeyword:
                for keyword in block.keywords ?? [] where !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if block.isRegex {
                        if let expression = try? NSRegularExpression(pattern: keyword) {
                            expressions.append(expression)
                        }
                    } else {
                        keywords.append(keyword)
                    }
                }
            default:
                break
            }
        }
    }

    @discardableResult
    func add(category: Int, keywords: [String], isRegex: Bool) -> Bool {
        let keywords = keywords.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !keywords.isEmpty,
              !isRegex || keywords.allSatisfy({ (try? NSRegularExpression(pattern: $0)) != nil }) else { return false }
        let maxID = blocks.map(\.id).max() ?? 0
        blocks.append(Block(id: maxID + 1, category: category, type: Self.typeKeyword,
                            keywords: keywords, username: nil, uid: nil, isRegex: isRegex))
        save()
        return true
    }

    @discardableResult
    func addUser(category: Int, username: String, uid: String) -> Bool {
        let uid = uid.trimmingCharacters(in: .whitespacesAndNewlines)
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let userId = Int64(uid) ?? 0
        guard userId != 0 || !username.isEmpty,
              !blocks.contains(where: { $0.category == category && matchesUser($0, id: userId, name: username) }) else {
            return false
        }
        let maxID = blocks.map(\.id).max() ?? 0
        blocks.append(Block(id: maxID + 1, category: category, type: Self.typeUser,
                            keywords: nil, username: username, uid: userId == 0 ? nil : String(userId), isRegex: false))
        save()
        return true
    }

    func remove(id: Int) {
        blocks.removeAll { $0.id == id }
        save()
    }

    @discardableResult
    func addForum(name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !shouldBlock(forumName: name) else { return false }
        blocks.append(Block(id: (blocks.map(\.id).max() ?? 0) + 1,
                            category: Self.categoryBlackList, type: Self.typeForum,
                            keywords: [name], username: nil, uid: nil, isRegex: false))
        save()
        return true
    }

    func shouldBlock(forumName: String) -> Bool {
        let name = forumName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return false }
        return blockedForumNames.contains(name)
    }

    /// 关键词匹配仅用于评论及通知。
    func shouldBlock(content: String) -> Bool {
        guard !content.isEmpty else { return false }
        if keywords.contains(where: { content.contains($0) }) { return true }
        let range = NSRange(content.startIndex..<content.endIndex, in: content)
        return expressions.contains { $0.firstMatch(in: content, range: range) != nil }
    }

    /// 用户屏蔽按 UID 或非空用户名匹配。
    func shouldBlock(userId: Int64, userName: String?) -> Bool {
        if userId != 0, blockedUserIDs.contains(String(userId)) { return true }
        guard let userName, !userName.isEmpty else { return false }
        return blockedUsernames.contains(userName)
    }

    struct ThreadProjection: Identifiable {
        let thread: Tieba_ThreadInfo
        let blocked: Bool
        var id: Int64 { thread.tid }
    }

    /// Feed keywords remain comment-only; feed rows use forum and author rules.
    func projectThreads(_ threads: [Tieba_ThreadInfo], blockVideo: Bool, hideBlockedContent: Bool) -> [ThreadProjection] {
        threads.compactMap { thread in
            guard !blockVideo || !thread.isVideo else { return nil }
            let blocked = shouldBlock(forumName: thread.forumName) ||
                shouldBlock(userId: thread.authorID != 0 ? thread.authorID : thread.author.id,
                            userName: thread.author.name.isEmpty ? thread.author.nameShow : thread.author.name)
            guard !hideBlockedContent || !blocked else { return nil }
            return ThreadProjection(thread: thread, blocked: blocked)
        }
    }

    enum Visibility: Equatable { case visible, blocked, hidden }

    func visibility(authorID: Int64, authorName: String?, comment: String?, hideBlocked: Bool) -> Visibility {
        if shouldBlock(userId: authorID, userName: authorName) {
            return hideBlocked ? .hidden : .blocked
        }
        if let comment, shouldBlock(content: comment) { return .hidden }
        return .visible
    }

    func visibility(for subPost: Tieba_SubPostList, hideBlocked: Bool) -> Visibility {
        visibility(authorID: subPost.authorID != 0 ? subPost.authorID : subPost.author.id,
                   authorName: subPost.author.name.isEmpty ? subPost.author.nameShow : subPost.author.name,
                   comment: subPost.content.map(\.text).joined(), hideBlocked: hideBlocked)
    }

    private func matchesUser(_ block: Block, id: Int64, name: String?) -> Bool {
        guard block.type == Self.typeUser, !block.isRegex else { return false }
        return (id != 0 && block.uid == String(id)) || (name?.isEmpty == false && block.username == name)
    }
}
