import Foundation

extension Array where Element == Tieba_PbContent {
    /// Inline counterpart of PbContentView, retaining server-provided name/ID aliases.
    var previewText: String {
        PbContentPreviewCache.shared.text(for: self)
    }
}

/// Keeps complete protobuf keys only within a small, explicitly estimated memory budget.
final class PbContentPreviewCache: @unchecked Sendable {
    static let shared = PbContentPreviewCache()
    private let cache: BoundedRenderCache<[Tieba_PbContent], String>
    private static let maximumContentCount = 128
    private static let maximumPayloadBytes = 16 * 1024
    private static let stringFields: [KeyPath<Tieba_PbContent, String>] = [
        \.text, \.link, \.src, \.bsize, \.bigSrc, \.bigSize, \.cdnSrc, \.bigCdnSrc,
        \.imgType, \.c, \.voiceMd5, \.dynamic, \.static, \.originSrc, \.mediaSubtitle, \.cdnSrcActive
    ]

    init(maximumCount: Int = 512, maximumCost: Int = 2 * 1024 * 1024) {
        cache = BoundedRenderCache(maximumCount: maximumCount, maximumCost: maximumCost)
    }

    var count: Int { cache.count }
    var totalCost: Int { cache.totalCost }

    func text(for contents: [Tieba_PbContent]) -> String {
        if contents.count <= Self.maximumContentCount, let cached = cache.value(for: contents) {
            return cached
        }
        var result = ""
        for content in contents {
            switch Int(content.type) {
            case 2:
                EmoticonManager.shared.register(id: content.text, name: content.c)
                result += TiebaTextParser.emoticonToken(id: content.text, name: content.c)
            case 4: result += content.text.hasPrefix("@") ? content.text : "@" + content.text
            case 3, 20: result += "[图片]"
            case 5: result += "[视频]"
            case 10: result += "[语音]"
            default: result += content.text
            }
        }
        if let keyCost = Self.retainedKeyCost(contents), result.utf8.count <= Self.maximumPayloadBytes {
            // Registration completes before insertion. Emoticon mappings only grow, so hits
            // retain the alias side effect without repeating work; changed aliases change the key.
            cache.insert(result, for: contents, cost: keyCost + result.utf8.count * 2 + 128)
        }
        return result
    }

    private static func retainedKeyCost(_ contents: [Tieba_PbContent]) -> Int? {
        guard contents.count <= maximumContentCount, contents.capacity <= maximumContentCount else { return nil }
        var bytes = 0
        for content in contents {
            // Avoid retaining opaque or nested payloads that this estimate cannot bound.
            guard !content.hasMemeInfo, content.unknownFields.data.isEmpty else { return nil }
            for field in stringFields {
                let length = content[keyPath: field].utf8.count
                guard length <= maximumPayloadBytes - bytes else { return nil }
                bytes += length
            }
        }
        // Include protobuf storage and strings from the key, not just the rendered value.
        return 128 + contents.count * 512 + contents.capacity * MemoryLayout<Tieba_PbContent>.stride + bytes * 2
    }
}

/// ThreadInfo 的 UI 辅助扩展（对应 Android `StringUtil` / `Extensions` 的取值逻辑）
extension Tieba_ThreadInfo {
    /// 帖子的**业务 id**（tid）。
    ///
    /// 注意：贴吧的 `ThreadInfo` 有两个 id 字段——
    /// - `id`（proto 字段 1）：主题帖的 tid，`/c/f/pb/page` 的 `kz` 要用它
    /// - `threadID`（proto 字段 2）：部分接口（如 store_thread）返回的记录 id
    ///
    /// Android 端导航统一用 `id`（见 `ThreadInfo.id` 的取值），iOS 必须一致，
    /// 否则帖子详情页会拉到错误内容或直接 404。
    var tid: Int64 { id != 0 ? id : threadID }

    var displayAuthorName: String {
        AuthorResolver.displayName(author, fallbackID: authorID)
    }

    /// 头像 URL：`http://tb.himg.baidu.com/sys/portrait/item/{portrait}`
    var authorAvatarURL: URL? { Self.portraitURL(author.portrait) }

    static func portraitURL(_ portrait: String) -> URL? {
        let value = portrait.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.hasPrefix("//") || value.contains("://") { return tiebaImageURL(value) }
        return tiebaImageURL("http://tb.himg.baidu.com/sys/portrait/item/\(value)")
    }

    /// 相对时间（Android `lastTimeInt` 为 unix 秒）
    var relativeTime: String {
        relativeTime(for: .lastReply)
    }

    /// 列表时间必须与当前排序口径一致，不能始终显示最后回复时间。
    func relativeTime(for basis: ThreadDisplayTime) -> String {
        let timestamp: Int64
        switch basis {
        case .lastReply:
            timestamp = Int64(lastTimeInt)
        case .created:
            timestamp = Int64(createTime)
        }
        return timestamp > 0 ? CommunityDateFormatting.shared.relative(timestamp) : ""
    }

    /// 摘要（Android `ThreadInfo.abstractText` 1:1）：type 0/40 纯文本（多空格压缩）、
    /// 9/27/35 同文本、type 2 = 表情段（text=id, c=名字 → 动态注册 + `#(名字)`）
    var abstractText: String {
        TiebaTextParser.normalized(richAbstract.previewText)
    }

    /// 缩略图列表（最多 3 张，对应 FeedCard ThreadMedia）
    /// 图片加载模式（Android HabitSettings）：1 全部原图（origin 优先）/ 2 全部不加载
    var mediaURLs: [URL] {
        let mode = UserDefaults.standard.integer(forKey: "image_load_mode")
        guard mode != 2 else { return [] }
        return media.prefix(3).compactMap { m in
            // Android ImageUtil.getUrl(isSmallPic=true)：bigPic > srcPic > originPic 第一个非空；
            // 全部原图模式 origin 优先
            let candidates = mode == 1
                ? [m.originPic, m.bigPic, m.srcPic]
                : [m.bigPic, m.srcPic, m.originPic]
            return candidates.lazy.compactMap(tiebaImageURL).first
        }
    }

    var videoThumbnailURL: URL? {
        TiebaVideoDescriptor.thread(self)?.posterURL
    }

    /// 是否是投票帖（poll_info 存在且 options 非空即视为投票帖）
    var isPoll: Bool { hasPollInfo && !pollInfo.options.isEmpty }

    /// 是否视频帖（「不看视频贴」开关用）
    var isVideo: Bool { hasVideoInfo || richAbstract.contains { $0.type == 5 } }

    /// 是否直播帖（Android 列表过滤用）
    var isLive: Bool { alaInfo.liveID != 0 }

    /// 是否置顶（Android 会单独渲染）
    var isTopThread: Bool { isTop != 0 }
}

enum ThreadDisplayTime: Equatable, Sendable {
    case lastReply
    case created
}

extension Tieba_Post {
    var displayAuthorName: String {
        AuthorResolver.displayName(author, fallbackID: authorID)
    }
    var authorAvatarURL: URL? { Tieba_ThreadInfo.portraitURL(author.portrait) }
}

extension Tieba_SubPostList {
    var displayAuthorName: String {
        AuthorResolver.displayName(author, fallbackID: authorID)
    }
    var authorAvatarURL: URL? { Tieba_ThreadInfo.portraitURL(author.portrait) }
}

/// 作者身份徽章（楼主 / 吧主 / 小吧主）。
/// 判定规则对齐上游 `User.bawuType`：`is_bawu == 1` 时 `bawu_type == "manager"` 为吧主，
/// 其余取值一律视为小吧主。`is_manager` 只参与删帖权限判断，不用于身份展示，避免误标。
enum ThreadAuthorBadge: Equatable {
    case threadAuthor
    case forumManager
    case forumAssistant

    var title: String {
        switch self {
        case .threadAuthor: "楼主"
        case .forumManager: "吧主"
        case .forumAssistant: "小吧主"
        }
    }

    static func resolve(author: Tieba_User, threadAuthorID: Int64, authorID: Int64 = 0) -> [ThreadAuthorBadge] {
        var badges: [ThreadAuthorBadge] = []
        let resolvedID = author.id != 0 ? author.id : authorID
        if threadAuthorID != 0, resolvedID != 0, resolvedID == threadAuthorID {
            badges.append(.threadAuthor)
        }
        if let role = forumRole(of: author) { badges.append(role) }
        return badges
    }

    static func forumRole(of author: Tieba_User) -> ThreadAuthorBadge? {
        // 与上游 `User.bawuType` 完全一致：只有 is_bawu == 1 才是吧务。
        // is_bawu 为 0 时即使残留 bawu_type 也不标身份，避免把普通用户误标成吧务。
        guard author.isBawu == 1 else { return nil }
        let raw = author.bawuType.trimmingCharacters(in: .whitespacesAndNewlines)
        switch raw.lowercased() {
        case "manager": return .forumManager
        case "assist", "assistant": return .forumAssistant
        default:
            if raw.contains("小吧") { return .forumAssistant }
            if raw.contains("吧主") { return .forumManager }
            return .forumAssistant
        }
    }
}

/// user_list 作者映射（Android ThreadViewModel/FrsPageRepository 的 join 逻辑）：
/// proto 响应里 post/threadInfo 只带 author_id，作者详情集中在 user_list，
/// 客户端必须按 id 关联——否则楼层/列表作者名与头像为空。
enum AuthorResolver {
    static func map(_ users: [Tieba_User]) -> [Int64: Tieba_User] {
        var dict: [Int64: Tieba_User] = [:]
        for u in users where u.id != 0 {
            dict[u.id] = resolve(u, id: u.id, users: dict)
        }
        return dict
    }

    static func displayName(_ author: Tieba_User, fallbackID: Int64 = 0) -> String {
        let name = displayAccountName(
            username: author.name.trimmingCharacters(in: .whitespacesAndNewlines),
            nickname: author.nameShow.trimmingCharacters(in: .whitespacesAndNewlines),
            showBoth: DisplayNamePolicy.shared.showBothUsernameAndNickname)
        if !name.isEmpty { return name }
        let uid = author.id != 0 ? author.id : fallbackID
        return uid != 0 ? "用户 \(uid)" : "贴吧用户"
    }

    /// Preserve populated inline author fields and fill sparse messages from user_list.
    static func resolve(_ author: Tieba_User, id: Int64, users: [Int64: Tieba_User]) -> Tieba_User {
        let key = id != 0 ? id : author.id
        guard let known = users[key] else { return author }
        var result = author
        if result.id == 0 { result.id = known.id }
        if result.name.isEmpty { result.name = known.name }
        if result.nameShow.isEmpty { result.nameShow = known.nameShow }
        if result.portrait.isEmpty { result.portrait = known.portrait }
        if result.ipAddress.isEmpty { result.ipAddress = known.ipAddress }
        if result.levelID == 0 { result.levelID = known.levelID }
        if result.levelName.isEmpty { result.levelName = known.levelName }
        if result.isBawu == 0 { result.isBawu = known.isBawu }
        if result.bawuType.isEmpty { result.bawuType = known.bawuType }
        if result.isManager == 0 { result.isManager = known.isManager }
        return result
    }
}

enum ThreadLinkResolver {
    enum Destination: Hashable {
        case tieba(TiebaLinkParser.Destination)
        case external(URL)
    }
    struct Resolved: Equatable {
        let displayText: String
        let destination: Destination
    }

    static func resolve(_ raw: String, visibleText: String? = nil) -> Resolved? {
        let source = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return nil }
        let url = unwrap(source)
        let shown = visibleText?.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = (shown?.isEmpty == false && shown != "网页链接") ? shown! : url.absoluteString
        if let route = TiebaLinkParser.parse(url: url) {
            return Resolved(displayText: display, destination: .tieba(route))
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return Resolved(displayText: display, destination: .external(url))
    }

    static func firstURL(in text: String) -> Resolved? {
        guard let range = text.range(of: #"https?://[^\s<>]+"#, options: .regularExpression) else { return nil }
        let candidate = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,，。)]}）"))
        return resolve(candidate)
    }

    private static func unwrap(_ value: String) -> URL {
        guard let url = URL(string: value), let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host?.lowercased().hasSuffix("tieba.baidu.com") == true,
              components.path.contains("checkurl"),
              let target = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let unwrapped = URL(string: target), ["http", "https"].contains(unwrapped.scheme?.lowercased() ?? "") else {
            return URL(string: value) ?? URL(fileURLWithPath: "/")
        }
        return unwrapped
    }
}

enum ThreadDeletePermission {
    static func canDeleteTopic(currentUser: Tieba_User, isAuthor: Bool) -> Bool {
        isAuthor || currentUser.isBawu != 0 || currentUser.isManager != 0 || !currentUser.bawuType.isEmpty
    }
}

/// 帖子楼层分页游标。贴吧 pn 从 0 请求时回 currentPage=1，pn=1 会重复第一页，
/// 因此后续请求必须按响应 currentPage + 1 推进。仅在请求成功后 commit。
struct ThreadPageCursor {
    private(set) var currentPage = 0
    private(set) var hasMore = true

    func requestedPage(forNextPage: Bool) -> Int {
        guard forNextPage else { return 0 }
        return currentPage == 0 ? 0 : currentPage + 1
    }

    static func previousPage(before page: Int) -> Int? {
        guard page > 0 else { return nil }
        return page == 2 ? 0 : page - 1
    }

    mutating func commit(requestedPage: Int, responseCurrentPage: Int, hasMore: Bool) {
        currentPage = max(responseCurrentPage, requestedPage == 0 ? 1 : requestedPage)
        self.hasMore = hasMore
    }
}

struct SequentialPageCursor {
    private(set) var page = 0

    func requestedPage(refresh: Bool) -> Int {
        refresh ? 1 : max(1, page + 1)
    }

    mutating func commit(page: Int) {
        self.page = max(1, page)
    }
}

struct QueryPageCursor<Query: Equatable> {
    private(set) var query: Query?
    private var page = 0
    private var hasMore = false

    func nextPage(for query: Query) -> Int? {
        guard self.query == query, hasMore else { return nil }
        return page + 1
    }

    mutating func commit(query: Query, page: Int, hasMore: Bool) {
        self.query = query
        self.page = page
        self.hasMore = hasMore
    }
}

struct RequestGeneration {
    private(set) var value: UInt64 = 0

    mutating func begin() -> UInt64 {
        value &+= 1
        return value
    }

    func isCurrent(_ request: UInt64) -> Bool {
        request == value
    }
}

func uniqueItems<Item, ID: Hashable>(
    _ items: [Item], existingIDs: Set<ID>, id: (Item) -> ID
) -> [Item] {
    var seen = existingIDs
    return items.filter { seen.insert(id($0)).inserted }
}

extension Tieba_ThreadInfo {
    /// author 为空时从 user_list 按 authorID 回填（Android userList.find { it.id == authorId }）
    mutating func resolveAuthor(_ users: [Int64: Tieba_User]) {
        author = AuthorResolver.resolve(author, id: authorID, users: users)
    }
}

extension Tieba_Post {
    mutating func resolveAuthor(_ users: [Int64: Tieba_User]) {
        author = AuthorResolver.resolve(author, id: authorID, users: users)
        var previews = subPostList
        for index in previews.subPostList.indices {
            previews.subPostList[index].resolveAuthor(users)
        }
        if !previews.subPostList.isEmpty { subPostList = previews }
    }
}

extension Tieba_SubPostList {
    mutating func resolveAuthor(_ users: [Int64: Tieba_User]) {
        author = AuthorResolver.resolve(author, id: authorID, users: users)
    }
}

extension Array where Element == Tieba_ThreadInfo {
    /// 批量回填（原地）
    mutating func resolveAuthors(_ users: [Int64: Tieba_User]) {
        for i in indices { self[i].resolveAuthor(users) }
    }
}

extension Array where Element == Tieba_Post {
    mutating func resolveAuthors(_ users: [Int64: Tieba_User]) {
        for i in indices { self[i].resolveAuthor(users) }
    }
}

extension String {
    var isNotEmpty: Bool { !isEmpty }
}

/// 数字缩写（Android getShortNumString：>=10000 → x.xW）
func shortNum(_ n: Int64) -> String {
    if n >= 10000 {
        return String(format: "%.1fW", Double(n) / 10000)
    }
    return String(n)
}

/// Unix 秒 → 相对时间描述
func relativeTime(fromUnixSeconds seconds: Int64) -> String {
    guard seconds > 0 else { return "" }
    return CommunityDateFormatting.shared.relative(seconds)
}

/// Unix 秒 → 绝对时间
func formattedTime(fromUnixSeconds seconds: Int64) -> String {
    guard seconds > 0 else { return "" }
    return CommunityDateFormatting.shared.absolute(seconds)
}

/// Formatters are expensive to create; serialize access across decoding/render queues.
private final class CommunityDateFormatting: @unchecked Sendable {
    static let shared = CommunityDateFormatting()
    private let lock = NSLock()
    private let relativeFormatter = RelativeDateTimeFormatter()
    private let absoluteFormatter = DateFormatter()

    private init() {
        relativeFormatter.locale = Locale(identifier: "zh_CN")
        absoluteFormatter.locale = Locale(identifier: "zh_CN")
        absoluteFormatter.dateFormat = "yyyy-MM-dd HH:mm"
    }

    func relative(_ seconds: Int64) -> String {
        lock.lock(); defer { lock.unlock() }
        return relativeFormatter.localizedString(for: Date(timeIntervalSince1970: TimeInterval(seconds)), relativeTo: Date())
    }

    func absolute(_ seconds: Int64) -> String {
        lock.lock(); defer { lock.unlock() }
        return absoluteFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(seconds)))
    }
}
