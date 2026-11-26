import SwiftUI
import UIKit

/// Each native tab owns an independent navigation history. Details inherit that stack.
@MainActor
struct RootView: View {
    @Environment(AppState.self) var appState
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    private let notifyBadge = NotifyBadge.shared
    @State private var selectedTab = 0
    @State private var explorePath: [AppRoute] = []
    @State private var forumsPath: [AppRoute] = []
    @State private var notificationsPath: [AppRoute] = []
    @State private var profilePath: [AppRoute] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var photoRoute: ExternalRoute?
    @State private var bottomDock = BottomDockState()

    struct ExternalRoute: Identifiable {
        let id = UUID()
        let route: AppRoute
    }

    init() {
        // 启动首选页（Android HabitSettings：首页/进吧/消息）
        let prefs = AppPreferences.shared
        let start = min(max(prefs.startPage, 0), 2)
        _selectedTab = State(initialValue: prefs.hideExplore && start == 0 ? 1 : start)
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

    /// 字体缩放 → DynamicTypeSize（8 档映射，标准=large 基准档）
    private var dynamicSize: DynamicTypeSize {
        let s = prefs.fontScale
        if s < 0.83 { return .xSmall }
        if s < 0.88 { return .small }
        if s < 0.93 { return .medium }
        if s < 0.98 { return .large }        // iOS 默认基准
        if s < 1.03 { return .large }
        if s < 1.08 { return .xLarge }
        if s < 1.13 { return .xxLarge }
        if s < 1.20 { return .xxxLarge }
        return .accessibility1
    }

    var body: some View {
        nativeTabs
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if horizontalSizeClass == .compact {
                BottomDock(mode: dockMode, thread: bottomDock.controls(tab: selectedTab, route: activeRoute),
                           selection: $selectedTab, hideExplore: prefs.hideExplore,
                           badge: notifyBadge.count, suppressed: bottomDock.isSuppressed(tab: selectedTab))
            }
        }
        // 强制导航栏玻璃材质跟随应用内主题（修复 iOS 26 滚动后胶囊变浅色不跟随深色）
        .toolbarColorScheme(usesDarkTheme ? .dark : .light, for: .navigationBar)
        .tint(tintColor)
        .preferredColorScheme(prefs.followSystemNight ? nil : (usesDarkTheme ? .dark : .light))
        .dynamicTypeSize(dynamicSize)
        .onChange(of: prefs.hideExplore) { _, hidden in
            if hidden && selectedTab == 0 { selectedTab = 1 }
        }
        .onChange(of: appState.account?.uid) { _, _ in
            explorePath = []
            forumsPath = []
            notificationsPath = []
            profilePath = []
            bottomDock.reset()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { notification in
            let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            bottomDock.keyboardVisible = (frame?.height ?? 0) > 1
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            bottomDock.keyboardVisible = false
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
        .dockModal(isPresented: photoRoute != nil)
        // 深链（Android tblite:// scheme 对齐）：tblite://thread/{tid}、tblite://forum/{kw}
        .onOpenURL { url in
            if let destination = TiebaLinkParser.parse(url: url) {
                open(destination.route)
                return
            }
            guard url.scheme == "tblite" else { return }
            let host = url.host ?? ""
            switch host {
            case "history":
                open(.history)
            case "notifications":
                selectedTab = 2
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
        .environment(\.bottomDock, bottomDock)
    }

    @ViewBuilder
    private var nativeTabs: some View {
        if #available(iOS 26, *) {
            adaptiveTabs.tabBarMinimizeBehavior(.never)
        } else if #available(iOS 18, *) {
            adaptiveTabs
        } else {
            TabView(selection: $selectedTab) {
                if !prefs.hideExplore {
                    ExploreView(path: $explorePath)
                        .environment(\.bottomDockTab, 0)
                        .tabItem { Label("发现", systemImage: "safari") }.tag(0)
                }
                HomeFeedPage(path: $forumsPath)
                    .environment(\.bottomDockTab, 1)
                    .tabItem { Label("进吧", systemImage: "square.grid.2x2") }.tag(1)
                NotificationsView(path: $notificationsPath)
                    .environment(\.bottomDockTab, 2)
                    .tabItem { Label("通知", systemImage: "bell") }.tag(2)
                    .badge(notifyBadge.count)
                ProfileView(path: $profilePath)
                    .environment(\.bottomDockTab, 3)
                    .tabItem { Label("我的", systemImage: "person.crop.circle") }.tag(3)
            }
        }
    }

    @available(iOS 18, *)
    private var adaptiveTabs: some View {
        TabView(selection: $selectedTab) {
            if !prefs.hideExplore {
                Tab("发现", systemImage: "safari", value: 0) {
                    ExploreView(path: $explorePath).environment(\.bottomDockTab, 0)
                }
            }
            Tab("进吧", systemImage: "square.grid.2x2", value: 1) {
                HomeFeedPage(path: $forumsPath).environment(\.bottomDockTab, 1)
            }
            Tab("通知", systemImage: "bell", value: 2) {
                NotificationsView(path: $notificationsPath).environment(\.bottomDockTab, 2)
            }
                .badge(notifyBadge.count)
            Tab("我的", systemImage: "person.crop.circle", value: 3) {
                ProfileView(path: $profilePath).environment(\.bottomDockTab, 3)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    private var activeRoute: AppRoute? {
        switch selectedTab {
        case 0: explorePath.last
        case 1: forumsPath.last
        case 2: notificationsPath.last
        default: profilePath.last
        }
    }

    private var dockMode: BottomDockMode {
        bottomDock.mode(tab: selectedTab, route: activeRoute, safeMode: prefs.safeMode)
    }

    private func open(_ route: AppRoute) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            switch selectedTab {
            case 0: explorePath.append(route)
            case 1: forumsPath.append(route)
            case 2: notificationsPath.append(route)
            default: profilePath.append(route)
            }
        }
    }
}
