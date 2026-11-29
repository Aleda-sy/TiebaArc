import Foundation

func mSignBatches<Item>(
    _ items: [Item], minimumLevel: Int64, maximumCount: Int,
    id: (Item) -> Int64?, level: (Item) -> Int64
) -> [[Int64]] {
    guard maximumCount > 0 else { return [] }
    var ids = Set<Int64>()
    var batches: [[Int64]] = []
    for item in items where level(item) >= minimumLevel {
        guard let id = id(item), id > 0, ids.insert(id).inserted else { continue }
        if batches.last?.count == maximumCount || batches.isEmpty { batches.append([]) }
        batches[batches.count - 1].append(id)
    }
    return batches
}

struct OKSignRequest {
    let path: String
    let parameters: [String: String]
    var headers: [String: String] = [:]

    private static func credentials(_ account: Account) -> [String: String] {
        ["BDUSS": account.bduss, "stoken": account.stoken, "user_id": account.uid,
         "tbs": account.tbs, "_client_version": ClientVersion.v12.rawValue]
    }

    static func configuration(account: Account) -> Self {
        Self(path: "/c/f/forum/getforumlist", parameters: credentials(account))
    }

    static func guide(page: Int, account: Account) -> Self {
        var params = credentials(account)
        params.merge(["sort_type": "3", "call_from": "3", "page_no": "\(page)",
                      "res_num": "50", "top_forum_num": "0"]) { _, new in new }
        return Self(path: "/c/f/forum/forumGuide", parameters: params)
    }

    static func single(name: String, id: Int64, tbs: String, account: Account, fromWidget: String) -> Self {
        var params = credentials(account)
        params.merge(["kw": name, "fid": "\(id)", "tbs": tbs,
                      "from_widget": fromWidget]) { _, new in new }
        return Self(path: "/c/c/forum/sign", parameters: params, headers: ["Cookie": "ka=open"])
    }

    static func batch(ids: [Int64], account: Account) -> Self {
        var params = credentials(account)
        params["forum_ids"] = ids.map(String.init).joined(separator: ",")
        params["authsid"] = "null"
        return Self(path: "/c/c/forum/msign", parameters: params)
    }

    static func decode<Response: Decodable>(_ type: Response.Type, from data: Data) throws -> Response {
        // Official responses also carry errors in error.errno / error.err_no.
        if let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let nested = object["error"] as? [String: Any] ?? [:]
            func number(_ value: Any?) -> Int? {
                if let value = value as? String { return Int(value) }
                return (value as? NSNumber)?.intValue
            }
            let codes = [number(object["error_code"]), number(nested["errno"]), number(nested["err_no"])]
            if let code = codes.compactMap({ $0 }).first(where: { $0 != 0 }) {
                let messages = [object["error_msg"], nested["usermsg"], nested["errmsg"]]
                    .compactMap { $0 as? String }.filter { !$0.isEmpty }
                throw TiebaAPIError.apiError(code: code, message: messages.isEmpty ? "签到接口错误 \(code)" : messages.joined(separator: " / "))
            }
        }
        return try TiebaJSONClient.decode(type, from: data)
    }
}

struct OKSignConfiguration {
    let minimumLevel: Int64
    let batchSize: Int

    static func decode(_ data: Data) throws -> Self {
        struct Response: Decodable {
            let level: FlexibleInt?
            let msign_step_num: FlexibleInt?
            let can_use: FlexibleInt?
        }
        let value = try OKSignRequest.decode(Response.self, from: data)
        if value.can_use?.value == 0 { return Self(minimumLevel: 0, batchSize: 0) }
        guard let level = value.level?.value, let count = value.msign_step_num?.value else {
            throw OKSigner.SignError.message("签到配置缺少等级或批量上限，请稍后重试")
        }
        return Self(minimumLevel: max(0, level), batchSize: max(0, Int(count)))
    }
}

struct OKSignGuidePage {
    struct Forum: Decodable {
        let forum_id: FlexibleInt?
        let forum_name: String?
        let level_id: FlexibleInt?
        let is_sign: FlexibleInt?

        var id: Int64 { forum_id?.value ?? 0 }
        var name: String { forum_name ?? "" }
        var level: Int64 { level_id?.value ?? 0 }
        var isSigned: Bool { is_sign?.value == 1 }
    }

    let forums: [Forum]
    let hasMore: Bool

    static func decode(_ data: Data) throws -> Self {
        struct More: Decodable {
            let value: Bool
            init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let flag = try? container.decode(Bool.self) { value = flag }
                else if let flag = try? container.decode(Int.self) { value = flag != 0 }
                else { value = try container.decode(String.self) == "1" }
            }
        }
        struct Response: Decodable {
            let like_forum: [Forum]?
            let like_forum_has_more: More?
            let is_login: FlexibleInt?
        }
        let value = try OKSignRequest.decode(Response.self, from: data)
        if value.is_login?.value == 0 { throw SignError.notAuthenticated }
        guard let forums = value.like_forum else {
            throw OKSigner.SignError.message("关注吧列表缺少 like_forum，无法开始签到，请重试")
        }
        guard forums.allSatisfy({ $0.id > 0 && !$0.name.isEmpty }) else {
            throw OKSigner.SignError.message("关注吧资料不完整，无法确定签到目标，请重试")
        }
        return Self(forums: forums, hasMore: value.like_forum_has_more?.value ?? false)
    }

    private enum SignError: LocalizedError {
        case notAuthenticated
        var errorDescription: String? { "登录状态已失效，请重新登录后签到" }
    }
}

/// Android SingleAccountSigner: fetch every guide page, batch eligible forums, then single-sign the rest.
enum OKSigner {
    struct SignProgress {
        var total: Int
        var signedCount: Int = 0
        var successCount: Int = 0
        var skippedCount: Int = 0
        var failureCount: Int = 0
        var currentForum: String = ""
        var currentIndex: Int = 0
        var stage: String = "正在获取签到列表…"
        var finished: Bool = false
        var completedNormally: Bool = false
        var errorText: String?
    }

    enum SignError: LocalizedError {
        case message(String)
        var errorDescription: String? {
            switch self { case .message(let text): return text }
        }
    }

    @MainActor struct Client {
        var account: () -> Account?
        var post: (OKSignRequest) async throws -> Data
        var delay: () async throws -> Void

        static func live(slowMode: Bool) -> Self {
            Self(account: { ActiveAccount.snapshot() },
                 post: { request in
                    try await TiebaJSONClient.shared.post(path: request.path, params: request.parameters,
                                                         channel: .official, forceLogin: true,
                                                         headers: request.headers, timeoutInterval: 15)
                 }, delay: {
                    let milliseconds = slowMode ? Int.random(in: 3500...7999) : 2000
                    try await Task.sleep(nanoseconds: UInt64(milliseconds) * 1_000_000)
                 })
        }

        func checkedAccount(expectedUID: String) throws -> Account {
            try Task.checkCancellation()
            guard let account = account(), account.uid == expectedUID else {
                throw SignError.message("当前账号已切换或退出，签到已停止")
            }
            let fields = [("UID", account.uid), ("BDUSS", account.bduss),
                          ("STOKEN", account.stoken), ("TBS", account.tbs)]
            if let missing = fields.first(where: { $0.1.isEmpty }) {
                throw SignError.message("登录信息缺少 \(missing.0)，请重新登录后重试")
            }
            return account
        }
    }

    @MainActor private static var runningUIDs = Set<String>()

    @MainActor static func run(account: Account,
                    slowMode: Bool = true,
                    useMSign: Bool = true,
                    failAutoStop: Bool = true,
                    client: Client? = nil,
                    onProgress: @escaping @MainActor (SignProgress) -> Void) async -> Bool {
        var progress = SignProgress(total: 0)
        let client = client ?? .live(slowMode: slowMode)
        guard runningUIDs.insert(account.uid).inserted else {
            progress.finished = true
            progress.errorText = "此账号已有签到任务正在执行"
            onProgress(progress)
            return false
        }
        defer { runningUIDs.remove(account.uid) }
        onProgress(progress)
        do {
            var config = OKSignConfiguration(minimumLevel: 0, batchSize: 0)
            if useMSign {
                progress.stage = "正在获取签到配置…"
                onProgress(progress)
                let current = try client.checkedAccount(expectedUID: account.uid)
                config = try OKSignConfiguration.decode(await client.post(.configuration(account: current)))
            }
            var allForums: [OKSignGuidePage.Forum] = []
            var seenIDs = Set<Int64>()
            var page = 1
            while true {
                let current = try client.checkedAccount(expectedUID: account.uid)
                progress.stage = "正在获取关注吧（第 \(page) 页）…"
                onProgress(progress)
                let response = try OKSignGuidePage.decode(await client.post(.guide(page: page, account: current)))
                _ = try client.checkedAccount(expectedUID: account.uid)
                let added = response.forums.filter { seenIDs.insert($0.id).inserted }
                allForums.append(contentsOf: added)
                guard response.hasMore else { break }
                guard !added.isEmpty else { throw SignError.message("关注吧分页未返回新数据，请稍后重试") }
                page += 1
            }
            let forums = allForums.filter { !$0.isSigned }
            progress.total = forums.count
            progress.skippedCount = allForums.count - forums.count
            progress.stage = "准备签到"
            onProgress(progress)
            guard !forums.isEmpty else {
                progress.finished = true
                progress.completedNormally = true
                onProgress(progress)
                return true
            }
            var signedIDs = Set<Int64>()
            if useMSign, config.batchSize > 0 {
                let batches = mSignBatches(forums, minimumLevel: config.minimumLevel,
                                          maximumCount: config.batchSize, id: { $0.id }, level: { $0.level })
                for ids in batches {
                    let current = try client.checkedAccount(expectedUID: account.uid)
                    progress.currentIndex = min(progress.total, progress.signedCount + 1)
                    progress.stage = "正在批量签到（本批 \(ids.count) 个吧）…"
                    onProgress(progress)
                    do {
                        let data = try await client.post(.batch(ids: ids, account: current))
                        let response = try OKSignRequest.decode(MultiSignResponse.self, from: data)
                        _ = try client.checkedAccount(expectedUID: account.uid)
                        signedIDs.formUnion(response.confirmedSignedIDs.intersection(ids))
                        progress.signedCount = signedIDs.count
                        progress.successCount = signedIDs.count
                        onProgress(progress)
                    } catch {
                        _ = try client.checkedAccount(expectedUID: account.uid)
                        progress.stage = "批量签到失败，改为逐吧签到：\(error.localizedDescription)"
                        onProgress(progress)
                        break
                    }
                }
            }
            let remaining = forums.filter { !signedIDs.contains($0.id) }
            for (index, forum) in remaining.enumerated() {
                let current = try client.checkedAccount(expectedUID: account.uid)
                progress.currentForum = forum.name
                progress.currentIndex = progress.signedCount + 1
                progress.stage = "正在签第 \(progress.currentIndex)/\(progress.total) 个吧：\(forumDisplayName(forum.name))"
                onProgress(progress)
                do {
                    let request = OKSignRequest.single(name: forum.name, id: forum.id, tbs: current.tbs,
                                                      account: current, fromWidget: "1")
                    let data = try await client.post(request)
                    _ = try OKSignRequest.decode(ForumSignResponse.self, from: data)
                    _ = try client.checkedAccount(expectedUID: account.uid)
                    progress.successCount += 1
                } catch {
                    _ = try client.checkedAccount(expectedUID: account.uid)
                    guard isSingleForumBusinessError(error) else { throw error }
                    progress.failureCount += 1
                    let reason = String(error.localizedDescription.prefix(72))
                    let failure = "\(forumDisplayName(forum.name))：\(reason)"
                    progress.errorText = progress.errorText.map { "\($0)；\(failure)" } ?? failure
                    if failAutoStop {
                        progress.signedCount += 1
                        progress.finished = true
                        onProgress(progress)
                        return false
                    }
                }
                progress.signedCount += 1
                onProgress(progress)
                if index < remaining.count - 1 { try await client.delay() }
            }
            _ = try client.checkedAccount(expectedUID: account.uid)
            progress.finished = true
            progress.completedNormally = true
            onProgress(progress)
            return progress.successCount == progress.total
        } catch {
            progress.errorText = friendlyErrorMessage(error)
            progress.finished = true
            onProgress(progress)
            return false
        }
    }

    private static func friendlyErrorMessage(_ error: Error) -> String {
        if error is CancellationError || (error as? URLError)?.code == .cancelled {
            return "签到已停止"
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .timedOut, .networkConnectionLost, .cannotConnectToHost,
                 .notConnectedToInternet, .dnsLookupFailed:
                return "签到请求超时或网络不可用，请稍后重试"
            default:
                break
            }
        }
        return error.localizedDescription
    }

    private static func isSingleForumBusinessError(_ error: Error) -> Bool {
        guard let apiError = error as? TiebaAPIError else { return false }
        if case .apiError = apiError { return true }
        return false
    }
}
