import SwiftUI
import UIKit

/// Scene lifecycle and external routes; UIKit owns navigation and system tab-bar safe areas.
@MainActor
struct RootView: View {
    @Environment(AppState.self) var appState
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    private let notifyBadge = NotifyBadge.shared
    @State private var photoRoute: ExternalRoute?
    @State private var router: TiebaNavigationRouter

    struct ExternalRoute: Identifiable {
        let id = UUID()
        let route: AppRoute
    }

    init() {
        // 启动首选页（Android HabitSettings：首页/进吧/消息）
        let prefs = AppPreferences.shared
        let start = min(max(prefs.startPage, 0), 2)
        _router = State(initialValue: TiebaNavigationRouter(startTab: prefs.hideExplore && start == 0 ? 1 : start))
    }

    /// 夜间主题：跟随系统时取系统色板，否则按用户选择的深色主题判定
    private var usesDarkTheme: Bool {
        if prefs.followSystemNight { return systemColorScheme == .dark }
        return (AppTheme(rawValue: prefs.darkTheme) ?? .greyDark).isDark
    }

    /// 全局 tint：自定义主色优先，否则当前主题主色（Android colorPrimary）
    private var tintColor: Color {
        if !prefs.customPrimaryColor.isEmpty {
            return Color(hexString: prefs.customPrimaryColor)
        }
        return (AppTheme(rawValue: prefs.darkTheme) ?? .tieba).primary
    }


    var body: some View {
        NativeNavigationShell(router: router, appState: appState, hideExplore: prefs.hideExplore,
                              badge: notifyBadge.count,
                              colorScheme: prefs.followSystemNight ? nil : (usesDarkTheme ? .dark : .light),
                              tintColor: tintColor)
        .ignoresSafeArea()
        // 强制导航栏玻璃材质跟随应用内主题（修复 iOS 26 滚动后胶囊变浅色不跟随深色）
        .toolbarColorScheme(usesDarkTheme ? .dark : .light, for: .navigationBar)
        .tint(tintColor)
        .preferredColorScheme(prefs.followSystemNight ? nil : (usesDarkTheme ? .dark : .light))
        .onChange(of: prefs.hideExplore) { _, hidden in
            if hidden { router.select(tab: 1) }
        }
        .onChange(of: appState.account?.uid) { _, _ in
            router.reset()
        }
        // 剪贴板链接「打开」的真实跳转（对齐 Android 深链：/p/{tid} → 帖子，/f?kw= → 吧）
        .modifier(ClipBoardLinkDialog(
            onOpenThread: { tid in
                open(.thread(id: tid, title: "", forumId: 0))
            },
            onOpenForum: { kw in
                open(.forum(kw))
            }))
        #if DEBUG
        // 模拟器验收辅助（仅 Debug 构建）：simctl launch … -openThread <tid> / -openPhoto <url>
        .onAppear {
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-openThread"), i + 1 < args.count,
               let tid = Int64(args[i + 1]) {
                open(.thread(id: tid, title: "", forumId: 0))
            }
            if let i = args.firstIndex(of: "-openPhoto"), i + 1 < args.count {
                let url = args[i + 1]
                photoRoute = ExternalRoute(route: .photoView(
                    items: [PicViewItem(id: tiebaPicId(from: url), url: url, originUrl: url)],
                    index: 0))
            }
        }
        #endif
        .fullScreenCover(item: $photoRoute) { item in
            NavigationStack {
                RouteView(route: item.route)
                    .tiebaNavigationDestinations()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") { photoRoute = nil }
                                .tint(.primary)
                        }
                    }
            }
            .tint(tintColor)
        }
        // TiebaArc primary scheme; the upstream tblite alias remains available.
        .onOpenURL { url in
            if let destination = TiebaLinkParser.parse(url: url) {
                open(destination.route)
                return
            }
            guard ["tiebaarc", "tblite"].contains(url.scheme?.lowercased() ?? "") else { return }
            let host = url.host ?? ""
            switch host {
            case "history":
                open(.history)
            case "notifications":
                router.select(tab: 2)
            default:
                break
            }
        }
        .task(id: appState.account?.uid) {
            let uid = appState.account?.uid ?? ""
            async let warm: Void = TabSnapshotStore.shared.prewarm(uid: uid)
            if appState.isLoggedIn { _ = try? await TabSnapshotStore.shared.refreshForums(uid: uid) }
            await warm
        }
        .task(id: appState.account?.uid) {
            if scenePhase == .active { await NotifyScheduler.pollOnce() }
            await appState.runAutoSignIfDue()
        }
        .onChange(of: scenePhase) { _, phase in
            // 回前台补执行（当天已签/未到时间由方法内部判定）
            if phase == .active {
                Task {
                    await NotifyScheduler.pollOnce()
                    await appState.runAutoSignIfDue()
                }
            }
        }
    }

    private func open(_ route: AppRoute) {
        router.open(route)
    }
}
