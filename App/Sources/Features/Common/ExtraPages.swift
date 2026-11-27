import SwiftUI
import WebKit
import PhotosUI

// MARK: - WebView 内嵌页（对应 Android WebViewPage）

struct WebViewPage: View {
    let url: URL

    @State private var title = ""
    @State private var reloadToken = 0

    var body: some View {
        WebView(url: url, title: $title, reloadToken: reloadToken)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(title.isEmpty ? url.host ?? "网页" : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        UIPasteboard.general.string = url.absoluteString
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    // 在浏览器内打开（Android WebViewPage 菜单对齐）
                    if url.scheme?.hasPrefix("http") == true {
                        Button {
                            UIApplication.shared.open(url)
                        } label: {
                            Image(systemName: "safari")
                                .foregroundStyle(.primary)
                        }
                        .tint(.primary)
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                                .foregroundStyle(.primary)
                        }
                        .tint(.primary)
                    }
                    Button {
                        reloadToken += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                }
            }
    }
}

struct WebView: UIViewRepresentable {
    let url: URL
    @Binding var title: String
    var reloadToken: Int

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        let entry = Self.navigationURL(url)
        let cookies = Self.loginCookies(for: entry)
        if cookies.isEmpty {
            wv.load(URLRequest(url: entry))
        } else {
            let store = wv.configuration.websiteDataStore.httpCookieStore
            Task { @MainActor [weak wv] in
                for cookie in cookies {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        store.setCookie(cookie, completionHandler: { continuation.resume() })
                    }
                }
                wv?.load(URLRequest(url: entry))
            }
        }
        return wv
    }

    private static let authenticatedHosts: Set<String> = [
        "tieba.baidu.com", "tiebac.baidu.com", "wappass.baidu.com",
    ]

    private static func navigationURL(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "http", url.port == nil,
              let host = url.host?.lowercased(), authenticatedHosts.contains(host) else { return url }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = "https"
        return components?.url ?? url
    }

    private static func loginCookies(for url: URL) -> [HTTPCookie] {
        guard url.scheme?.lowercased() == "https", url.port == nil || url.port == 443,
              let host = url.host?.lowercased(), authenticatedHosts.contains(host),
              let account = TiebaJSONClient.shared.accountProvider() else { return [] }
        // Scope imported credentials to this HTTPS host and install them before navigation.
        return [("BDUSS", account.bduss), ("STOKEN", account.stoken)].compactMap { name, value in
            guard !value.isEmpty else { return nil }
            return HTTPCookie(properties: [
                .domain: host, .path: "/", .name: name, .value: value, .secure: "TRUE",
            ])
        }
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        if reloadToken != context.coordinator.lastReloadToken {
            context.coordinator.lastReloadToken = reloadToken
            wv.reload()
        }
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: WebView
        var lastReloadToken = 0

        init(_ parent: WebView) { self.parent = parent }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {}
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.title = webView.title ?? ""
        }
    }
}

// MARK: - 修改资料（对应 Android EditProfileActivity / profileModify）

struct ProfileEditDraft {
    var nickName = ""
    var intro = ""
    var sex = 0
    var birthdayTime: Int64 = 0
    var birthdayShowStatus = false

    init() { }

    init(user: Tieba_User) {
        nickName = user.nameShow.isEmpty ? user.name : user.nameShow
        intro = user.intro
        sex = Int(user.sex)
        birthdayTime = user.birthdayInfo.birthdayTime
        birthdayShowStatus = user.birthdayInfo.birthdayShowStatus != 0
    }
}

@MainActor
struct EditProfilePage: View {
    @Environment(AppState.self) private var appState
    @Bindable private var prefs = AppPreferences.shared
    @State private var draft = ProfileEditDraft()
    @State private var hasLoaded = false
    @State private var loading = false
    @State private var requestGeneration = RequestGeneration()
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Group {
            Form {
                Section("昵称") {
                    TextField("昵称", text: $draft.nickName)
                        .disabled(!hasLoaded || busy)
                }
                Section("简介") {
                    TextField("简介（最多 500 字）", text: $draft.intro, axis: .vertical)
                        .lineLimit(3...6)
                        .disabled(!hasLoaded || busy)
                    if draft.intro.count > 500 {
                        Text("简介超过 500 字限制").font(.caption).foregroundStyle(.red)
                    }
                }
                Section("性别") {
                    Picker("性别", selection: $draft.sex) {
                        Text("保密").tag(0)
                        Text("男").tag(1)
                        Text("女").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!hasLoaded || busy)
                }
                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        if busy {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            Text("保存").frame(maxWidth: .infinity).bold()
                        }
                    }
                    .disabled(!hasLoaded || draft.nickName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || draft.intro.count > 500 || busy || prefs.safeMode)
                    if loading {
                        HStack(spacing: 8) { ProgressView(); Text("正在读取当前资料…") }
                            .font(.footnote)
                    } else if !hasLoaded {
                        Button("重新读取资料") { Task { await load() } }
                    }
                    if prefs.safeMode {
                        Text("安全模式已开启，修改资料已禁用。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("先读取当前资料后才可保存；生日与生日可见性保持原设置。")
                }
            }
            .navigationTitle("修改资料")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: appState.account?.uid) { await load() }
        }
    }

    private func load() async {
        guard !Task.isCancelled else { return }
        let generation = requestGeneration.begin()
        hasLoaded = false
        guard let uid = appState.account?.uid, let numericUID = Int64(uid) else {
            loading = false
            message = "请先登录后再修改资料"
            return
        }
        loading = true
        message = nil
        defer { if requestGeneration.isCurrent(generation) { loading = false } }
        do {
            let data = try await TiebaEndpoints.userProfile(client: .shared, uid: numericUID,
                                                           selfUid: numericUID, isSelf: true)
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account?.uid == uid else { return }
            try UserProfileIdentity.validate(data, targetUID: numericUID)
            draft = ProfileEditDraft(user: data.user)
            hasLoaded = true
        } catch {
            guard !Task.isCancelled, requestGeneration.isCurrent(generation), appState.account?.uid == uid else { return }
            message = error.localizedDescription
        }
    }

    private func submit() async {
        guard hasLoaded, !busy, let uid = appState.account?.uid else { return }
        if AppPreferences.shared.safeMode {
            message = "安全模式已开启，写操作被拦截"
            return
        }
        busy = true
        defer { busy = false }
        do {
            _ = try await TiebaWriteEndpoints.profileModify(
                nickName: draft.nickName.trimmingCharacters(in: .whitespacesAndNewlines),
                intro: draft.intro, sex: draft.sex,
                birthdayTime: draft.birthdayTime, birthdayShowStatus: draft.birthdayShowStatus)
            guard appState.account?.uid == uid else { return }
            message = "保存成功"
        } catch {
            guard appState.account?.uid == uid else { return }
            message = error.localizedDescription
        }
    }
}

// MARK: - 通用标签帖子流（对应 Android GeneralTabListPage，V12_POST 通道）

@MainActor
struct GeneralTabListPage: View {
    let forumId: Int64
    let forumName: String
    let tab: TabInfo

    struct TabInfo: Hashable, Identifiable {
        let id: Int32
        let name: String
        let type: Int32

        var tabID: Int32 { id }
        var tabName: String { name }
        var tabType: Int32 { type }
    }

    @State private var threads: [Tieba_ThreadInfo] = []
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var page = 1
    @State private var hasMore = true
    @State private var lastThreadId: Int64 = 0

    var body: some View {
        Group {
            Group {
                if isLoading && threads.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let err = errorText, threads.isEmpty {
                    UnavailableView(title: "加载失败", systemImage: "list.bullet", description: err)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ThreadListView(threads: threads,
                                           onLoadMore: { await loadMore() })
                        }
                    }
                    .refreshable { await load() }
                }
            }
            .navigationTitle(tab.name.isEmpty ? forumDisplayName(forumName) : tab.name)
            .navigationBarTitleDisplayMode(.inline)
            .task { if threads.isEmpty { await load() } }
        }
    }

    private func load() async {
        isLoading = true
        page = 1
        lastThreadId = 0
        defer { isLoading = false }
        do {
            let data = try await TiebaExtraEndpoints.generalTabList(
                client: .shared, tabId: tab.id, forumId: forumId,
                page: 1, tabName: tab.name, sortType: 0, tabType: Int(tab.type))
            threads = data.generalList.filter { !$0.isLive }
            lastThreadId = threads.last?.id ?? 0
            hasMore = data.hasMore_p != 0
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoading, hasMore else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let next = page + 1
            let data = try await TiebaExtraEndpoints.generalTabList(
                client: .shared, tabId: tab.id, forumId: forumId,
                page: next, tabName: tab.name, sortType: 0, tabType: Int(tab.type),
                lastThreadId: lastThreadId)
            let more = data.generalList.filter { !$0.isLive }
            threads += more
            lastThreadId = threads.last?.id ?? lastThreadId
            page = next
            hasMore = data.hasMore_p != 0
        } catch {
            errorText = error.localizedDescription
        }
    }
}

// MARK: - 图片上传（对应 Android ImageUploader：/c/s/uploadPicture）

enum ImageUploader {
    struct UploadResult {
        var picId: String
        var width: Int
        var height: Int
        var contentCode: String { "#(pic,\(picId),\(width),\(height))" } // ReplyPage.kt:328
    }

    private static let chunkSize = 512_000

    static func sizeLimit(original: Bool) -> Int { (original ? 10 : 5) * 1024 * 1024 }

    static func chunkRanges(byteCount: Int) -> [Range<Int>] {
        guard byteCount > 0 else { return [] }
        return stride(from: 0, to: byteCount, by: chunkSize).map { start in
            start..<(start + min(chunkSize, byteCount - start))
        }
    }

    static func resourceID(for data: Data) -> String {
        Signer.md5Hex(data).uppercased() + String(chunkSize)
    }

    static func chunkBody(data: Data, number: Int, isFinal: Bool, resourceID: String,
                          byteCount: Int, width: Int, height: Int, original: Bool,
                          forumName: String, watermark: Int, common: [String: String]) -> Data {
        var parts = common
        parts.merge([
            "alt": "json", "chunkNo": "\(number)", "groupId": "1", "height": "\(height)",
            "isFinish": isFinal ? "1" : "0", "is_bjh": "0", "pic_water_type": "\(watermark)",
            "resourceId": resourceID, "saveOrigin": original ? "1" : "0",
            "size": "\(byteCount)", "width": "\(width)",
        ]) { _, uploadValue in uploadValue }
        if !forumName.isEmpty {
            parts["forum_name"] = forumName
            parts["small_flow_fname"] = forumName
        }
        return ProtobufEnvelope.build(data: data, sToken: nil,
                                      commonParts: parts.map { ($0.key, $0.value) }, filePartName: "chunk")
    }

    private struct Response: Decodable {
        struct PicInfo: Decodable {
            struct Item: Decodable {
                let width: FlexibleInt?
                let height: FlexibleInt?
            }
            let originPic: Item?
        }
        let error_msg: String?
        let picId: FlexibleString?
        let picInfo: PicInfo?
        let width: FlexibleInt?
        let height: FlexibleInt?
    }

    static func upload(imageData: Data, width: Int, height: Int, original: Bool,
                       forumName: String, watermark: Int, account: Account) async throws -> UploadResult {
        guard !account.uid.isEmpty else { throw TiebaAPIError.notLoggedIn }
        guard !imageData.isEmpty, imageData.count <= sizeLimit(original: original), width > 0, height > 0 else {
            throw TiebaAPIError.apiError(code: -1, message: "图片大小或尺寸无效")
        }
        let channel = TiebaJSONChannel.official
        let endpoint = URL(string: "\(channel.base)/c/s/uploadPicture")!
        let resourceID = resourceID(for: imageData)
        let ranges = chunkRanges(byteCount: imageData.count)
        for (index, range) in ranges.enumerated() {
            try Task.checkCancellation()
            let isFinal = index == ranges.count - 1
            var common = channel.commonParams()
            common.merge(TiebaJSONChannel.defaultCommonParams(account: account)) { current, _ in current }
            // OfficialTiebaApi.uploadPicture 排除这两个公共参数。
            common.removeValue(forKey: "swan_game_ver")
            common.removeValue(forKey: "sdk_ver")

            var req = URLRequest(url: endpoint, timeoutInterval: 60)
            req.httpMethod = "POST"
            req.httpShouldHandleCookies = false
            req.setValue(ProtobufEnvelope.contentType, forHTTPHeaderField: "Content-Type")
            req.setValue(channel.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue(account.uid, forHTTPHeaderField: "client_user_token")
            req.setValue(DeviceIdentity.shared.newCUID, forHTTPHeaderField: "CUID")
            req.setValue(DeviceIdentity.shared.newCUID, forHTTPHeaderField: "CUID_GALAXY2")
            req.setValue(DeviceIdentity.shared.c3Aid, forHTTPHeaderField: "CUID_GALAXY3")
            req.setValue("\(CommonRequestBuilder.initTime)", forHTTPHeaderField: "CLIENT_LOG_ID")
            req.setValue("ka=open;BAIDUID=\(ClientUtils.baiduId)", forHTTPHeaderField: "Cookie")
            req.httpBody = chunkBody(data: imageData.subdata(in: range), number: index + 1,
                                     isFinal: isFinal, resourceID: resourceID, byteCount: imageData.count,
                                     width: width, height: height, original: original,
                                     forumName: forumName, watermark: watermark, common: common)

            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            guard (200...299).contains(http.statusCode) else { throw TiebaAPIError.httpStatus(http.statusCode) }
            let result = try TiebaJSONClient.decode(Response.self, from: data)
            if isFinal {
                guard let picId = result.picId?.value, !picId.isEmpty, picId != "0" else {
                    throw TiebaAPIError.apiError(code: -1, message: result.error_msg ?? "上传未返回图片编号")
                }
                let w = result.picInfo?.originPic?.width?.value ?? result.width?.value ?? Int64(width)
                let h = result.picInfo?.originPic?.height?.value ?? result.height?.value ?? Int64(height)
                return UploadResult(picId: picId, width: w > 0 ? Int(w) : width, height: h > 0 ? Int(h) : height)
            }
        }
        throw URLError(.badServerResponse)
    }
}

// MARK: - 投票（对应 Android ThreadUiIntent.PollThread：/c/c/post/addPollPost?cmd=309006）

extension TiebaExtraEndpoints {
    /// 投票（options 为选中项 id 逗号分隔，ThreadPage.kt:1700 selectedIds.joinToString(",")）
    static func addPollPost(client: TiebaAPIClient, forumId: Int64,
                            threadId: Int64, options: String) async throws {
        var data = Tieba_AddPollPost_AddPollPostRequestDate()
        data.forumID = UInt64(max(0, forumId))
        data.threadID = UInt64(max(0, threadId))
        data.options = options
        var req = Tieba_AddPollPost_AddPollPostRequest()
        req.data = data
        _ = try await client.request(
            path: "/c/c/post/addPollPost", cmd: 309006,
            requestData: req, responseType: Tieba_AddPollPost_AddPollPostReponse.self,
            channel: TiebaAPIClient.v12Post)
    }
}
