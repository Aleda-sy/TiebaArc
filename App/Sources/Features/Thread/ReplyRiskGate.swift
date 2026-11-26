import SwiftUI
import UIKit

struct ReplyRiskState {
    enum Phase { case blocked, warning, composer }
    var doNotAskAgain = false
    private var accepted = false

    func phase(safeMode: Bool, skipWarning: Bool) -> Phase {
        if safeMode { return .blocked }
        return accepted || skipWarning ? .composer : .warning
    }

    mutating func accept() -> Bool {
        accepted = true
        return doNotAskAgain
    }
}

struct OfficialReplyDestination {
    let webURL: URL
    let appURL: URL

    init?(threadID: Int64, postID: Int64 = 0) {
        guard threadID > 0, let web = URL(string: "https://tieba.baidu.com/p/\(threadID)") else { return nil }
        var app = URLComponents()
        app.scheme = "com.baidu.tieba"
        app.host = "unidispatch"
        app.path = "/pb"
        // Same official-client dispatch used by Android's reply handoff.
        app.queryItems = [URLQueryItem(name: "tid", value: String(threadID)),
                          URLQueryItem(name: "obj_locate", value: postID > 0 ? "comment_lzl_cut_guide" : "pb_reply"),
                          URLQueryItem(name: "obj_source", value: "wise"),
                          URLQueryItem(name: "is_anchor_to_comment", value: "1")]
        if postID > 0 { app.queryItems?.append(URLQueryItem(name: "hightlight_anchor_pid", value: String(postID))) }
        guard let appURL = app.url else { return nil }
        webURL = web
        self.appURL = appURL
    }
}

/// Consent is presented before constructing the editor, so no keyboard or draft opens prematurely.
@MainActor
struct ReplyRiskGate<Content: View>: View {
    let threadID: Int64
    var postID: Int64 = 0
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss
    @Bindable private var prefs = AppPreferences.shared
    @State private var state = ReplyRiskState()
    @State private var openingOfficial = false
    @State private var showBrowserFallback = false

    var body: some View {
        Group {
            switch state.phase(safeMode: prefs.safeMode, skipWarning: prefs.skipReplyRiskWarning) {
            case .composer:
                content()
            case .blocked:
                NavigationStack {
                    ContentUnavailableView {
                        Label("安全模式已开启", systemImage: "checkmark.shield")
                    } description: {
                        Text("当前仅浏览，回帖已拦截。可在设置中关闭安全模式后重试。")
                    } actions: {
                        Button("关闭") { dismiss() }
                    }
                    .navigationTitle("回复")
                    .navigationBarTitleDisplayMode(.inline)
                }
            case .warning:
                warning
            }
        }
        .alert("未能打开百度贴吧官方版", isPresented: $showBrowserFallback) {
            Button("在浏览器打开") {
                guard let destination = OfficialReplyDestination(threadID: threadID, postID: postID) else { return }
                UIApplication.shared.open(destination.webURL)
                dismiss()
            }
            Button("留在此处", role: .cancel) { }
        } message: {
            Text("请确认已安装官方版，也可以在系统浏览器打开当前帖子。")
        }
    }

    private var warning: some View {
        NavigationStack {
            Form {
                Section {
                    Label("第三方客户端回帖风险", systemImage: "exclamationmark.shield")
                        .font(.headline)
                    Text("在第三方客户端中回复帖子可能存在账号风控风险；如需仅浏览防误触，可在设置中开启「安全模式」。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Toggle("下次不再提示", isOn: $state.doNotAskAgain)
                        .accessibilityIdentifier("replyRisk.skip")
                }
                Section {
                    Button { Task { await openOfficial() } } label: {
                        Label("前往百度贴吧官方版继续回帖", systemImage: "arrow.up.forward.app")
                    }
                    .disabled(openingOfficial)
                    .accessibilityIdentifier("replyRisk.official")
                    Button {
                        if state.accept() { prefs.skipReplyRiskWarning = true }
                    } label: {
                        Label("忽略，继续回帖", systemImage: "square.and.pencil")
                    }
                    .disabled(openingOfficial)
                    .accessibilityIdentifier("replyRisk.continue")
                    Button("退出回帖", role: .cancel) { dismiss() }
                        .accessibilityIdentifier("replyRisk.cancel")
                }
            }
            .navigationTitle("回帖提醒")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func openOfficial() async {
        guard !openingOfficial,
              let destination = OfficialReplyDestination(threadID: threadID, postID: postID) else { return }
        openingOfficial = true
        defer { openingOfficial = false }
        let universal = await UIApplication.shared.open(destination.webURL, options: [.universalLinksOnly: true])
        if universal { dismiss(); return }
        let app = await UIApplication.shared.open(destination.appURL)
        if app { dismiss() } else { showBrowserFallback = true }
    }
}
