import SwiftUI
import UIKit

/// Scene lifecycle and external routes; UIKit owns navigation and system tab-bar safe areas.
@MainActor
struct RootView: View {
    @Environment(AppState.self) var appState
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    private let notifyBadge = NotifyBadge.shared
    @State private var photoRoute: ExternalRoute?
    @State private var router: TiebaNavigationRouter
    @State private var availableUpdate: AboutRelease?
    @State private var showOnboarding = false
    @State private var updateCheckState = AutomaticUpdateCheckState()
    @State private var highRefreshRateController = HighRefreshRateController()
    @AppStorage("updates.ignoredVersion") private var ignoredUpdateVersion = ""

    struct ExternalRoute: Identifiable {
        let id = UUID()
        let route: AppRoute
    }

    init() {
        // 启动首选页（Android HabitSettings：首页/进吧/消息）
        let prefs = AppPreferences.shared
        let requested = RootTab(rawValue: min(max(prefs.startPage, 0), 2)) ?? .explore
        let resolved = RootTabVisibility.resolve(
            requested,
            hideExplore: prefs.hideExplore,
            hideNotifications: prefs.hideNotifications
        )
        _router = State(initialValue: TiebaNavigationRouter(startTab: resolved.rawValue))
    }

    private var usesDarkTheme: Bool {
        (prefs.preferredColorScheme ?? systemColorScheme) == .dark
    }

    private var tintColor: Color {
        prefs.resolvedAccentColor(for: usesDarkTheme ? .dark : .light)
    }


    var body: some View {
        ZStack(alignment: .bottom) {
            navigationShell
                .ignoresSafeArea()
            SignInCompletionBanner(manager: appState.signInManager)
                .padding(.bottom, horizontalSizeClass == .regular ? 20 : 72)
                .padding(.horizontal, 16)
        }
        .observeTiebaWindowSize()
        // 强制导航栏玻璃材质跟随应用内主题（修复 iOS 26 滚动后胶囊变浅色不跟随深色）
        .toolbarColorScheme(usesDarkTheme ? .dark : .light, for: .navigationBar)
        .tint(tintColor)
        .preferredColorScheme(prefs.preferredColorScheme)
        .onChange(of: horizontalSizeClass, initial: true) { _, sizeClass in
            guard sizeClass == .regular, !prefs.hasObservedRegularLayout else { return }
            prefs.hasObservedRegularLayout = true
        }
        .onAppear {
            NotifyScheduler.install()
            AppAppearanceBridge.apply(prefs.appearanceMode)
            updateHighRefreshRate()
            let needsOnboarding = !prefs.hasCompletedOnboarding
            if needsOnboarding { showOnboarding = true }
            updateCheckState.resolveStartup()
            if !needsOnboarding {
                Task { await checkForUpdate() }
            }
        }
        .onChange(of: prefs.appearanceMode) { _, mode in
            AppAppearanceBridge.apply(mode)
        }
        .onChange(of: prefs.forceHighRefreshRate) { _, _ in
            updateHighRefreshRate()
        }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView()
                .preferredColorScheme(prefs.preferredColorScheme)
        }
        .onChange(of: showOnboarding) { wasPresented, isPresented in
            if wasPresented && !isPresented {
                Task { await checkForUpdate() }
            }
        }
        .onChange(of: prefs.hideExplore) { _, hidden in
            if hidden { router.select(tab: 1) }
        }
        .onChange(of: prefs.hideNotifications) { _, hidden in
            if hidden { router.select(tab: RootTab.explore.rawValue) }
        }
        .onChange(of: appState.account?.uid) { _, _ in
            router.reset(dismissPresented: OnboardingFlowPolicy.shouldDismissPresentedDuringAccountReset(
                isOnboardingPresented: showOnboarding
            ))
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
            if let i = args.firstIndex(of: "-openForum"), i + 1 < args.count {
                open(.forum(args[i + 1]))
            }
            if let i = args.firstIndex(of: "-openPhoto"), i + 1 < args.count {
                let url = args[i + 1]
                photoRoute = ExternalRoute(route: .photoView(
                    items: [PicViewItem(id: tiebaPicId(from: url), url: url, originUrl: url)],
                    index: 0))
            }
            if args.contains("-p50Settings") {
                open(.settings)
            }
        }
        #endif
        .fullScreenCover(item: $photoRoute) { item in
            NavigationStack {
                RouteView(route: item.route)
                    .tiebaNavigationDestinations()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭", systemImage: "xmark") { photoRoute = nil }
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
        .sheet(item: $availableUpdate) { release in
            UpdateAvailableSheet(
                release: release,
                currentVersion: AboutVersion.installed,
                currentBuild: AboutInstalledBuild.current,
                onOpenAbout: { open(.settingsPage(.about)); availableUpdate = nil },
                onIgnore: { ignoredUpdateVersion = release.ignoredToken; availableUpdate = nil },
                onLater: { availableUpdate = nil }
            )
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await checkForUpdate() }
        }
        .task(id: appState.account?.uid) {
            let uid = appState.account?.uid ?? ""
            async let warm: Void = TabSnapshotStore.shared.prewarm(uid: uid)
            if appState.isLoggedIn { _ = try? await TabSnapshotStore.shared.refreshForums(uid: uid) }
            await warm
        }
        .task(id: appState.account?.uid) {
            await appState.runAutoSignIfDue()
            if scenePhase == .active { await NotifyScheduler.pollOnce() }
        }
        .onChange(of: scenePhase) { _, phase in
            updateHighRefreshRate()
            // 回前台补执行（当天已签/未到时间由方法内部判定）
            guard phase == .active else { return }
            Task { await handleForegroundActivation() }
        }
        .onDisappear { highRefreshRateController.stop() }
    }

    private var navigationShell: some View {
        NativeNavigationShell(
            router: router,
            appState: appState,
            hideExplore: prefs.hideExplore,
            hideNotifications: prefs.hideNotifications,
            badge: notifyBadge.count,
            colorScheme: prefs.preferredColorScheme,
            tintColor: tintColor
        )
    }

    private func handleForegroundActivation() async {
        await appState.runAutoSignIfDue()
        await NotifyScheduler.pollOnce()
    }

    private func checkForUpdate() async {
        #if DEBUG
        guard !DebugOfflineURLProtocol.enabled,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        #endif
        guard availableUpdate == nil,
              updateCheckState.shouldCheck(
                isStartupResolved: updateCheckState.isStartupResolved,
                isOnboardingPresented: showOnboarding,
                isChecking: appState.aboutUpdater.isChecking
              ) else { return }
        let currentVersion = AboutVersion.installed
        let currentBuild = AboutInstalledBuild.current
        let release = await appState.aboutUpdater.check(
            currentVersion: currentVersion,
            currentBuild: currentBuild,
            reportsStatus: false
        )
        guard !Task.isCancelled else { return }
        guard let release else { return }
        updateCheckState.record(success: true)
        if release.shouldPrompt(
            currentVersion: currentVersion,
            currentBuild: currentBuild,
            ignoredVersion: ignoredUpdateVersion
        ) {
            availableUpdate = release
        }
    }

    private func updateHighRefreshRate() {
        highRefreshRateController.update(enabled: prefs.forceHighRefreshRate,
                                         scenePhase: scenePhase)
    }

    private func open(_ route: AppRoute) {
        router.open(route)
    }
}
