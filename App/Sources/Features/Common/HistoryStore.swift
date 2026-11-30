import Foundation

/// 本地浏览历史（对应 Android Room `History` 表的轻量 iOS 版）。
/// UserDefaults JSON 持久化，上限 200 条，FIFO 淘汰。
enum HistoryStore {
    struct Item: Codable, Equatable {
        var type: Int          // 1=吧 2=贴
        var id: String         // 吧名或 tid
        var title: String
        var subtitle: String   // 吧名 / 摘要
        var avatar: String     // 头像 portrait 段（帖子作者）
        var timestamp: TimeInterval
    }

    private static let key = "tieba.history"
    private static let limit = 200

    static func all() -> [Item] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([Item].self, from: data) else { return [] }
        return list
    }

    /// 记录一条浏览（同一 id 去重后置顶；无痕模式开启时不记录——Android 不保存浏览记录）
    static func record(type: Int, id: String, title: String, subtitle: String, avatar: String) {
        guard !id.isEmpty else { return }
        guard !UserDefaults.standard.bool(forKey: "incognitoMode") else { return }
        var list = all().filter { !($0.type == type && $0.id == id) }
        list.insert(Item(type: type, id: id, title: title, subtitle: subtitle,
                         avatar: avatar, timestamp: Date().timeIntervalSince1970), at: 0)
        if list.count > limit { list = Array(list.prefix(limit)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    static func remove(type: Int, id: String) {
        var list = all()
        list.removeAll { $0.type == type && $0.id == id }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

struct RecentForumItem: Identifiable, Equatable {
    let name: String
    let avatar: String
    let intro: String
    let forumID: Int64
    let level: Int32

    var id: String { name.lowercased() }

    var preview: ForumPreview {
        ForumPreview(id: forumID, name: name, avatar: avatar, level: level, intro: intro)
    }
}

enum RecentForumHistory {
    /// Local visits are authoritative because ForumPage records them after a
    /// successful load. Remote history only fills metadata and additional rows.
    static func merged(local: [HistoryStore.Item],
                       remote: [Tieba_HistoryForumInfo],
                       limit: Int = 12) -> [RecentForumItem] {
        guard limit > 0 else { return [] }
        var order: [String] = []
        var entries: [String: RecentForumItem] = [:]

        for visit in local.filter({ $0.type == 1 }).sorted(by: { $0.timestamp > $1.timestamp }) {
            let name = visit.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            guard entries[key] == nil else { continue }
            order.append(key)
            entries[key] = RecentForumItem(
                name: name,
                avatar: visit.avatar.trimmingCharacters(in: .whitespacesAndNewlines),
                intro: visit.subtitle.trimmingCharacters(in: .whitespacesAndNewlines),
                forumID: 0,
                level: 0
            )
        }

        for forum in remote {
            let name = forum.forumName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            if var entry = entries[key] {
                entry = RecentForumItem(
                    name: name,
                    avatar: entry.avatar.isEmpty ? forum.avatar : entry.avatar,
                    intro: entry.intro,
                    forumID: entry.forumID == 0 ? forum.forumID : entry.forumID,
                    level: entry.level == 0 ? forum.levelID : entry.level
                )
                entries[key] = entry
            } else {
                order.append(key)
                entries[key] = RecentForumItem(
                    name: name,
                    avatar: forum.avatar.trimmingCharacters(in: .whitespacesAndNewlines),
                    intro: "",
                    forumID: forum.forumID,
                    level: forum.levelID
                )
            }
        }

        return order.prefix(limit).compactMap { entries[$0] }
    }
}
