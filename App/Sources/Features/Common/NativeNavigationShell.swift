import SwiftUI
import UIKit

enum RootTab: Int, CaseIterable, Hashable {
    case explore = 0
    case forums = 1
    case notifications = 2
    case profile = 3
}

enum RootTabVisibility {
    static func visibleTabs(hideExplore: Bool, hideNotifications: Bool) -> [RootTab] {
        RootTab.allCases.filter { tab in
            switch tab {
            case .explore: return !hideExplore
            case .notifications: return !hideNotifications
            case .forums, .profile: return true
            }
        }
    }

    static func resolve(_ requested: RootTab, hideExplore: Bool, hideNotifications: Bool) -> RootTab {
        let visible = visibleTabs(hideExplore: hideExplore, hideNotifications: hideNotifications)
        return visible.contains(requested) ? requested : (visible.first ?? .forums)
    }
}

/// Owns actions, not view state. All four UIKit stacks survive tab selection changes.
@MainActor
final class TiebaNavigationRouter {
    private weak var container: TiebaTabController?
    private var pending: [AppRoute] = []
    private var selectedTab: Int

    init(startTab: Int = 0) { selectedTab = startTab }

    func attach(_ controller: TiebaTabController) {
        container = controller
        controller.select(tab: selectedTab)
        let routes = pending
        pending.removeAll()
        for route in routes { controller.open(route, animated: false) }
    }

    func open(_ route: AppRoute) {
        guard let container else { pending.append(route); return }
        container.open(route)
    }

    func select(tab: Int) {
        selectedTab = tab
        container?.select(tab: tab)
    }

    func reset(dismissPresented: Bool = true) {
        pending.removeAll()
        container?.resetStacks(dismissPresented: dismissPresented)
    }
}

enum NativeNavigationPolicy {
    static func hidesBottomBar(isRoot: Bool, regularWidth: Bool) -> Bool {
        !isRoot && !regularWidth
    }

    static func usesLegacyHiding(isRoot: Bool, regularWidth: Bool, supportsVisibilityAPI: Bool) -> Bool {
        !supportsVisibilityAPI && hidesBottomBar(isRoot: isRoot, regularWidth: regularWidth)
    }
}

@MainActor
struct NativeNavigationShell: UIViewControllerRepresentable {
    let router: TiebaNavigationRouter
    let appState: AppState
    let hideExplore: Bool
    let hideNotifications: Bool
    let badge: Int
    let colorScheme: ColorScheme?
    let tintColor: Color

    func makeUIViewController(context: Context) -> TiebaTabController {
        let controller = TiebaTabController(appState: appState)
        controller.loadViewIfNeeded()
        controller.configure(hideExplore: hideExplore, hideNotifications: hideNotifications, badge: badge,
                             colorScheme: colorScheme, tintColor: UIColor(tintColor))
        router.attach(controller)
        return controller
    }

    func updateUIViewController(_ controller: TiebaTabController, context: Context) {
        controller.configure(hideExplore: hideExplore, hideNotifications: hideNotifications, badge: badge,
                             colorScheme: colorScheme, tintColor: UIColor(tintColor))
    }
}

@MainActor
final class TiebaTabController: UITabBarController, UITabBarControllerDelegate {
    private let appState: AppState
    private(set) var stacks: [UINavigationController] = []
    private var exploreHidden = false
    private var notificationsHidden = false
    private var isConfigured = false

    init(appState: AppState) {
        self.appState = appState
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        view.backgroundColor = .systemBackground
        updateTabBarMode()
        if #available(iOS 26, *) { tabBarMinimizeBehavior = .never }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (controller: TiebaTabController, _) in
            controller.invalidateBottomBarAppearances()
        }
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (controller: TiebaTabController, _) in
            controller.updateTabBarMode()
            controller.invalidateBottomBarAppearances()
            (controller.selectedViewController as? TiebaNavigationController)?.syncBottomBarVisibility()
        }
        let pages: [(String, String, String, AnyView)] = [
            ("发现", "safari", "safari.fill", AnyView(ExploreView())),
            ("进吧", "square.grid.2x2", "square.grid.2x2.fill", AnyView(HomeFeedPage())),
            ("通知", "bell", "bell.fill", AnyView(NotificationsView())),
            ("我的", "person.crop.circle", "person.crop.circle.fill", AnyView(ProfileView()))
        ]
        stacks = pages.enumerated().map { index, page in
            let navigation = TiebaNavigationController()
            let host = makeHost(page.3, navigation: navigation)
            host.title = page.0
            navigation.setViewControllers([host], animated: false)
            navigation.tabBarItem = UITabBarItem(title: page.0, image: UIImage(systemName: page.1),
                                                selectedImage: UIImage(systemName: page.2))
            navigation.tabBarItem.tag = index
            navigation.tabBarItem.accessibilityIdentifier = "native.tab.\(index)"
            navigation.navigationBar.tintColor = .label
            navigation.navigationBar.prefersLargeTitles = false
            return navigation
        }
        setViewControllers(stacks, animated: false)
    }

    func configure(hideExplore: Bool, hideNotifications: Bool, badge: Int,
                   colorScheme: ColorScheme?, tintColor: UIColor) {
        if !isConfigured || hideExplore != exploreHidden || hideNotifications != notificationsHidden {
            let current = selectedViewController
            exploreHidden = hideExplore
            notificationsHidden = hideNotifications
            let visible = RootTabVisibility.visibleTabs(
                hideExplore: hideExplore,
                hideNotifications: hideNotifications
            ).map { stacks[$0.rawValue] }
            setViewControllers(visible, animated: false)
            if let current, visible.contains(where: { $0 === current }) { selectedViewController = current }
            else { selectedViewController = visible.first }
            isConfigured = true
            (selectedViewController as? TiebaNavigationController)?.syncBottomBarVisibility()
        }
        let badgeText = badge > 0 ? (badge > 99 ? "99+" : String(badge)) : nil
        if stacks[2].tabBarItem.badgeValue != badgeText { stacks[2].tabBarItem.badgeValue = badgeText }
        let style: UIUserInterfaceStyle = colorScheme.map { $0 == .dark ? .dark : .light } ?? .unspecified
        if overrideUserInterfaceStyle != style {
            invalidateBottomBarAppearances()
            overrideUserInterfaceStyle = style
        }
        if tabBar.overrideUserInterfaceStyle != style {
            tabBar.overrideUserInterfaceStyle = style
        }
        // New UIHostingControllers do not inherit SwiftUI's root environment.
        // Keep UIKit content controls accented, and neutralize only navigation chrome.
        if view.tintColor != tintColor { view.tintColor = tintColor }
        if tabBar.tintColor != tintColor { tabBar.tintColor = tintColor }
    }

    private func updateTabBarMode() {
        if #available(iOS 18, *) {
            // The sidebar adds an expand/collapse control next to the tab group on
            // iPadOS. Every tab is already reachable from the always-visible tab
            // group, so the plain tab bar keeps the chrome identical on every width.
            if mode != .tabBar { mode = .tabBar }
        }
    }

    func select(tab: Int) {
        let index = min(max(tab, 0), stacks.count - 1)
        let resolved = RootTabVisibility.resolve(
            RootTab(rawValue: index) ?? .forums,
            hideExplore: exploreHidden,
            hideNotifications: notificationsHidden
        )
        let destination = stacks[resolved.rawValue]
        if selectedViewController !== destination { invalidateBottomBarAppearances() }
        selectedViewController = destination
        (selectedViewController as? TiebaNavigationController)?.syncBottomBarVisibility()
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        (viewController as? TiebaNavigationController)?.syncBottomBarVisibility()
    }

    func tabBarController(_ tabBarController: UITabBarController,
                          animationControllerForTransitionFrom fromVC: UIViewController,
                          to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        fromVC === toVC ? nil : NativeTabCrossfade()
    }

    func tabBarController(_ tabBarController: UITabBarController,
                          shouldSelect viewController: UIViewController) -> Bool {
        if selectedViewController !== viewController { invalidateBottomBarAppearances() }
        guard let navigation = viewController as? UINavigationController else { return true }
        let isSelected = selectedViewController === viewController
        let depth = navigation.viewControllers.count
        let isTransitioning = navigation.transitionCoordinator != nil
        let hasPresentedController = presentedViewController != nil || navigation.presentedViewController != nil
        if TabReselectionPolicy.shouldPopToRoot(
            isSelected: isSelected, depth: depth,
            isTransitioning: isTransitioning,
            hasPresentedController: hasPresentedController
        ) {
            navigation.popToRootViewController(animated: !UIAccessibility.isReduceMotionEnabled)
            return false
        }
        if TabReselectionPolicy.shouldDispatch(
            isSelected: isSelected, depth: depth,
            isTransitioning: isTransitioning,
            hasPresentedController: hasPresentedController
        ) {
            TabReselectionCenter.shared.reselect(tab: navigation.tabBarItem.tag)
        }
        return true
    }

    func open(_ route: AppRoute, animated: Bool = true) {
        guard let navigation = selectedViewController as? TiebaNavigationController else { return }
        push(route, on: navigation, animated: animated)
    }

    private func push(_ route: AppRoute, on navigation: TiebaNavigationController, animated: Bool = true) {
        // Ignore a second activation while UIKit is already transitioning. No gesture delegate override.
        guard navigation.transitionCoordinator == nil else { return }
        let target = makeHost(AnyView(RouteView(route: route)), navigation: navigation)
        target.route = route
        target.hidesBottomBarWhenPushed = navigation.legacyHidesBottomBar(isRoot: false)
        navigation.pushViewController(target, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    private func invalidateBottomBarAppearances() {
        for case let navigation as TiebaNavigationController in stacks {
            navigation.invalidateBottomBarAppearance()
        }
    }

    func resetStacks(dismissPresented: Bool = true) {
        invalidateBottomBarAppearances()
        Self.resetStacks(stacks, dismissPresented: dismissPresented)
    }

    static func resetStacks(_ stacks: [UINavigationController], dismissPresented: Bool) {
        for navigation in stacks {
            if dismissPresented {
                navigation.dismiss(animated: false)
            }
            navigation.popToRootViewController(animated: false)
        }
    }

    private func makeHost(_ content: AnyView, navigation: TiebaNavigationController) -> TiebaHostingController {
        let root = HostedTiebaPage(content: content)
            .environment(appState)
            .environment(\.openTiebaRoute, { [weak self, weak navigation] route in
                guard let self, let navigation else { return }
                self.push(route, on: navigation)
            })
        let host = TiebaHostingController(rootView: AnyView(root))
        return host
    }
}

@MainActor
final class TiebaNavigationController: UINavigationController, UINavigationControllerDelegate {
    private let bottomBarTransition = NativeTabBarTransitionCoordinator()

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (controller: TiebaNavigationController, _) in
            controller.updateBottomBarPolicy()
        }
    }

    func invalidateBottomBarAppearance() { bottomBarTransition.invalidateAppearance() }

    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        bottomBarTransition.recordRootAppearance(in: self)
        super.pushViewController(viewController, animated: animated)
    }

    private func updateBottomBarPolicy() {
        invalidateBottomBarAppearance()
        for (index, controller) in viewControllers.enumerated() {
            controller.hidesBottomBarWhenPushed = legacyHidesBottomBar(isRoot: index == 0)
        }
        bottomBarTransition.settle(in: self)
        (topViewController as? TiebaHostingController)?.applyNavigationChrome()
    }

    func legacyHidesBottomBar(isRoot: Bool) -> Bool {
        let supportsVisibilityAPI: Bool
        if #available(iOS 18, *) { supportsVisibilityAPI = true } else { supportsVisibilityAPI = false }
        return NativeNavigationPolicy.usesLegacyHiding(isRoot: isRoot,
            regularWidth: traitCollection.horizontalSizeClass == .regular,
            supportsVisibilityAPI: supportsVisibilityAPI)
    }

    override var childForStatusBarStyle: UIViewController? { topViewController }

    func syncBottomBarVisibility() { bottomBarTransition.settle(in: self) }

    func navigationController(_ navigationController: UINavigationController,
                              willShow viewController: UIViewController, animated: Bool) {
        (viewController as? TiebaHostingController)?.applyNavigationChrome()
        bottomBarTransition.prepare(in: self, showing: viewController, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController,
                              didShow viewController: UIViewController, animated: Bool) {
        bottomBarTransition.didShow(in: self)
        (viewController as? TiebaHostingController)?.applyNavigationChrome()
    }
}

@MainActor
final class TiebaHostingController: UIHostingController<AnyView> {
    var route: AppRoute?
    private var capturedTitle: String?
    private var explicitLeadingTitle: String?
    private var leadingTitleAction: (() -> Void)?
    private var leadingTitleView: NativeLeadingTitleView?
    private var leadingTitleItem: UIBarButtonItem?
    private let emptyTitleView = UIView(frame: .zero)

    func setLeadingTitle(_ title: String, action: (() -> Void)?) {
        explicitLeadingTitle = title
        leadingTitleAction = action
        applyTitleLayout()
    }

    func applyNavigationChrome() {
        guard let navigationController, navigationController.topViewController === self else { return }
        navigationController.navigationBar.tintColor = .label
        applyTitleLayout()
        setNeedsStatusBarAppearanceUpdate()
    }

    private func applyTitleLayout() {
        let regular = traitCollection.horizontalSizeClass == .regular
        // Custom leading titles avoid the editor layout's severely compressed automatic title.
        let style: UINavigationItem.ItemStyle = regular ? .editor : .navigator
        if navigationItem.style != style { navigationItem.style = style }
        if navigationItem.leftItemsSupplementBackButton != regular {
            navigationItem.leftItemsSupplementBackButton = regular
        }
        guard route != nil else { return }
        if regular {
            if let title = navigationItem.title, !title.isEmpty { capturedTitle = title }
            let title = explicitLeadingTitle ?? capturedTitle ?? ""
            if !title.isEmpty {
                let titleView = leadingTitleView ?? NativeLeadingTitleView(frame: .zero)
                titleView.maximumWidth = min(260, max(120, (view.bounds.width - 420) / 2 - 48))
                titleView.setTitle(title)
                titleView.action = leadingTitleAction
                if leadingTitleView == nil {
                    leadingTitleView = titleView
                    let item = UIBarButtonItem(customView: titleView)
                    if #available(iOS 26, *) { item.hidesSharedBackground = true }
                    leadingTitleItem = item
                }
                if let leadingTitleItem {
                    let preferredWidth = titleView.intrinsicContentSize.width
                    if leadingTitleItem.width != preferredWidth { leadingTitleItem.width = preferredWidth }
                    if navigationItem.leftBarButtonItems?.first !== leadingTitleItem {
                        navigationItem.leftBarButtonItems = [leadingTitleItem]
                    }
                }
            }
            if navigationItem.title?.isEmpty == false { navigationItem.title = "" }
            if navigationItem.titleView !== emptyTitleView { navigationItem.titleView = emptyTitleView }
        } else if leadingTitleView != nil || navigationItem.titleView === emptyTitleView {
            leadingTitleView = nil
            leadingTitleItem = nil
            navigationItem.leftBarButtonItems = nil
            navigationItem.titleView = nil
            if navigationItem.title?.isEmpty != false { navigationItem.title = capturedTitle }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.backButtonDisplayMode = .minimal
        applyTitleLayout()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        applyTitleLayout()
    }

}

/// Environment values do not cross a UIViewControllerRepresentable into new hosting roots.
private struct HostedTiebaPage: View {
    let content: AnyView
    @Bindable private var prefs = AppPreferences.shared
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content
            .dynamicTypeSize(dynamicSize)
            .tint(prefs.resolvedAccentColor(for: colorScheme))
            .observeTiebaWindowSize()
    }

    private var dynamicSize: DynamicTypeSize {
        let scale = prefs.fontScale
        if scale < 0.83 { return .xSmall }
        if scale < 0.88 { return .small }
        if scale < 0.93 { return .medium }
        if scale < 1.03 { return .large }
        if scale < 1.08 { return .xLarge }
        if scale < 1.13 { return .xxLarge }
        if scale < 1.20 { return .xxxLarge }
        return .accessibility1
    }
}
