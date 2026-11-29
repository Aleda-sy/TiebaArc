import SwiftUI
import WebKit

/// 登录页：WKWebView 加载百度通行证（对应 Android `LoginPage`）。
/// 登录完成后从 WKHTTPCookieStore 抓 BDUSS/STOKEN，再调 `/c/s/login` 换账号信息。
@MainActor
struct LoginView: View {
    @Environment(AppState.self) var appState
    @Environment(\.dismiss) private var dismiss
    @State private var statusText = ""
    @State private var isExchanging = false
    @State private var exchangeTask: Task<Void, Never>?
    @State private var isClearingCookies = false
    /// +1 强制 LoginWebView 重建（清除网页登录状态后）
    @State private var webViewToken = 0

    /// 登录后百度会跳到贴吧个人中心，用该地址判定登录完成
    static let loginURL = URL(string:
        "https://wappass.baidu.com/passport?login&u=https%3A%2F%2Ftieba.baidu.com%2Findex%2Ftbwise%2Fmine")!

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !statusText.isEmpty {
                    Text(statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(8)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
                LoginWebView(url: Self.loginURL) { bduss, stoken, cookieHeader in
                    guard !isExchanging, !isClearingCookies else { return }
                    isExchanging = true
                    exchangeTask = Task {
                        await exchangeAccount(bduss: bduss, stoken: stoken, cookieHeader: cookieHeader)
                    }
                }
                .id(webViewToken) // token 变化时重建 WebView（清除 Cookie 后强制重新登录）
            }
            .navigationTitle("登录百度账号")
            .tiebaNavigationDestinations()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .foregroundStyle(.primary)
                        .tint(.primary)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        // 刷新（Android LoginPage 顶栏刷新对齐）
                        Button {
                            webViewToken += 1
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                        }
                        Button(role: .destructive) {
                            isClearingCookies = true
                            statusText = "正在清除网页登录状态…"
                            webViewToken += 1
                        } label: {
                            Label("清除网页登录状态", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(.primary)
                    }
                    .tint(.primary)
                    .disabled(isExchanging || isClearingCookies)
                }
            }
            .task(id: isClearingCookies) {
                guard isClearingCookies else { return }
                await Self.clearBaiduCookies()
                guard !Task.isCancelled else { return }
                statusText = "已清除，请重新登录"
                isClearingCookies = false
            }
            .onDisappear {
                exchangeTask?.cancel()
                exchangeTask = nil
                isExchanging = false
            }
        }
    }

    /// 清除 WKWebView 中所有百度域 Cookie（排查旧登录状态残留；仅手动触发）
    static func clearBaiduCookies() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cookies = await store.allCookies()
        for c in cookies where Self.isBaiduCookieDomain(c.domain) {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                store.delete(c) { cont.resume() }
            }
        }
    }

    nonisolated static func isBaiduCookieDomain(_ domain: String) -> Bool {
        let domain = domain.lowercased()
        return domain == "baidu.com" || domain.hasSuffix(".baidu.com")
    }

    /// 用 BDUSS 换取账号信息（对应 Android `AccountUtil.fetchAccountFlow` 的核心步骤）
    private func exchangeAccount(bduss: String, stoken: String, cookieHeader: String) async {
        statusText = "获取账号信息…"
        do {
            var account = try await TiebaLoginClient.fetchAccount(bduss: bduss, stoken: stoken)
            try Task.checkCancellation()
            if !cookieHeader.isEmpty { account.cookie = cookieHeader }
            appState.updateAccount(account)
            statusText = ""
            exchangeTask = nil
            dismiss()
            await TiebaWriteEndpoints.sync()
        } catch {
            guard !Task.isCancelled else { return }
            statusText = "获取账号失败：\(error.localizedDescription)（可刷新后重试）"
            isExchanging = false
            exchangeTask = nil
        }
    }
}

/// WKWebView 登录壳：监听导航，落到贴吧个人中心后读取 Cookie
struct LoginWebView: UIViewRepresentable {
    let url: URL
    let onCookies: (_ bduss: String, _ stoken: String, _ cookieHeader: String) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = context.coordinator
        context.coordinator.attach(to: web)
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.detach()
        uiView.navigationDelegate = nil
        uiView.stopLoading()
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKHTTPCookieStoreObserver {
        var parent: LoginWebView
        weak var webView: WKWebView?
        private var lastSubmitted: (bduss: String, stoken: String)?
        private var pollTask: Task<Void, Never>?
        private var cookieStore: WKHTTPCookieStore?

        init(_ parent: LoginWebView) {
            self.parent = parent
            super.init()
        }

        func attach(to webView: WKWebView) {
            self.webView = webView
            let store = webView.configuration.websiteDataStore.httpCookieStore
            cookieStore = store
            store.add(self)
        }

        func detach() {
            pollTask?.cancel()
            pollTask = nil
            cookieStore?.remove(self)
            cookieStore = nil
            webView = nil
        }

        /// 对齐 Android 登录完成条件，同时轮询以覆盖 JS 导航。
        /// - URL 落在 tieba.baidu.com / tiebac.baidu.com 的 `/index/tbwise/`（登录成功的落点）
        /// - 该 URL 下 BDUSS **和** STOKEN 同时存在（缺一不提交，等待轮询）
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard self.webView === webView else { return }
            pollTask?.cancel()
            pollTask = Task { [weak self] in
                for _ in 0..<60 {
                    guard !Task.isCancelled else { return }
                    await self?.checkCookies()
                    do { try await Task.sleep(for: .seconds(1)) }
                    catch { return }
                }
            }
        }

        nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            Task { [weak self] in
                await self?.checkCookies()
            }
        }

        private func checkCookies() async {
            guard !Task.isCancelled, let webView, let cookieStore else { return }
            // 提交条件 1：URL 必须已在贴吧个人中心（Android 同款判定）
            guard let current = webView.url, Self.isOnTiebaMine(current) else { return }
            let cookies: [HTTPCookie] = await withCheckedContinuation { cont in
                cookieStore.getAllCookies { cont.resume(returning: $0) }
            }
            guard !Task.isCancelled, self.webView === webView, webView.url == current else { return }
            // 提交条件 2：按当前 URL 域名过滤（模拟 CookieManager.getCookie(url)），
            // BDUSS 与 STOKEN 必须同时存在
            let matched = Self.cookies(for: current, from: cookies)
            var bduss = "", stoken = ""
            var pairs: [String] = []
            for c in matched {
                pairs.append("\(c.name)=\(c.value)")
                if c.name.uppercased() == "BDUSS" { bduss = c.value }
                if c.name.uppercased() == "STOKEN" { stoken = c.value }
            }
            guard !bduss.isEmpty, !stoken.isEmpty,
                  lastSubmitted?.bduss != bduss || lastSubmitted?.stoken != stoken else { return }
            lastSubmitted = (bduss, stoken)
            // Android LoginPage：登录时保存 BAIDUID
            for c in matched where c.name.uppercased() == "BAIDUID" {
                ClientUtils.setBaiduId(c.value)
            }
            let header = pairs.joined(separator: "; ")
            parent.onCookies(bduss, stoken, header)
        }

        /// Android 判定：`url.startsWith("https://tieba.baidu.com/index/tbwise/")`（含 tiebac）
        nonisolated static func isOnTiebaMine(_ url: URL) -> Bool {
            let host = url.host?.lowercased() ?? ""
            guard url.scheme == "https", url.port == nil || url.port == 443,
                  host == "tieba.baidu.com" || host == "tiebac.baidu.com" else { return false }
            return url.path.hasPrefix("/index/tbwise/")
        }

        /// 模拟 `CookieManager.getCookie(url)` 的域名匹配：
        /// cookie 域（去前导点后）等于 host，或是 host 的父域
        nonisolated static func cookies(for url: URL, from all: [HTTPCookie]) -> [HTTPCookie] {
            let host = (url.host ?? "").lowercased()
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? url.path
            let now = Date()
            func matches(_ c: HTTPCookie) -> Bool {
                let domain = c.domain.lowercased()
                guard domain == host || (domain.hasPrefix(".") && domain.count > 1 &&
                    (String(domain.dropFirst()) == host || host.hasSuffix(domain))) else { return false }
                guard !c.isSecure || url.scheme == "https", c.expiresDate.map({ $0 > now }) ?? true else { return false }
                return path == c.path || path.hasPrefix(c.path.hasSuffix("/") ? c.path : c.path + "/")
            }
            var best: [String: HTTPCookie] = [:]
            for c in all where matches(c) {
                let key = c.name.uppercased()
                if let old = best[key] {
                    let domainLength = c.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).count
                    let oldDomainLength = old.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).count
                    if c.path.count > old.path.count || (c.path.count == old.path.count && domainLength > oldDomainLength) {
                        best[key] = c
                    }
                } else {
                    best[key] = c
                }
            }
            return best.values.sorted { $0.name < $1.name }
        }
    }
}
