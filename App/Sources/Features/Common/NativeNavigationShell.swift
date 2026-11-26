import SwiftUI
import UIKit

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

    func reset() {
        pending.removeAll()
        container?.resetStacks()
    }
}

enum NativeNavigationPolicy {
    static func hidesBottomBar(isRoot: Bool, regularWidth: Bool) -> Bool {
        !isRoot && !regularWidth
    }
}

@MainActor
struct NativeNavigationShell: UIViewControllerRepresentable {
    let router: TiebaNavigationRouter
    let appState: AppState
    let hideExplore: Bool
    let badge: Int
    let colorScheme: ColorScheme?
    let tintColor: Color

    func makeUIViewController(context: Context) -> TiebaTabController {
        let controller = TiebaTabController(appState: appState)
        controller.loadViewIfNeeded()
        controller.configure(hideExplore: hideExplore, badge: badge,
                             colorScheme: colorScheme, tintColor: UIColor(tintColor))
        router.attach(controller)
        return controller
    }

    func updateUIViewController(_ controller: TiebaTabController, context: Context) {
        controller.configure(hideExplore: hideExplore, badge: badge,
                             colorScheme: colorScheme, tintColor: UIColor(tintColor))
    }
}

@MainActor
final class TiebaTabController: UITabBarController, UITabBarControllerDelegate {
    private let appState: AppState
    private(set) var stacks: [UINavigationController] = []
    private var exploreHidden = false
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
        if #available(iOS 18, *) { mode = .tabBar }
        if #available(iOS 26, *) { tabBarMinimizeBehavior = .never }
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

    func configure(hideExplore: Bool, badge: Int, colorScheme: ColorScheme?, tintColor: UIColor) {
        if !isConfigured || hideExplore != exploreHidden {
            let current = selectedViewController
            exploreHidden = hideExplore
            let visible = hideExplore ? Array(stacks.dropFirst()) : stacks
            setViewControllers(visible, animated: false)
            if let current, visible.contains(where: { $0 === current }) { selectedViewController = current }
            else { selectedViewController = visible.first }
            isConfigured = true
            (selectedViewController as? TiebaNavigationController)?.syncBottomBarVisibility()
        }
        let badgeText = badge > 0 ? (badge > 99 ? "99+" : String(badge)) : nil
        if stacks[2].tabBarItem.badgeValue != badgeText { stacks[2].tabBarItem.badgeValue = badgeText }
        let style: UIUserInterfaceStyle = colorScheme.map { $0 == .dark ? .dark : .light } ?? .unspecified
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
        // New UIHostingControllers do not inherit SwiftUI's root environment.
        // Keep UIKit content controls accented, and neutralize only navigation chrome.
        if view.tintColor != tintColor { view.tintColor = tintColor }
        if tabBar.tintColor != tintColor { tabBar.tintColor = tintColor }
    }

    func select(tab: Int) {
        let index = min(max(tab, 0), stacks.count - 1)
        selectedViewController = stacks[index == 0 && exploreHidden ? 1 : index]
        (selectedViewController as? TiebaNavigationController)?.syncBottomBarVisibility()
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        (viewController as? TiebaNavigationController)?.syncBottomBarVisibility()
    }

    func open(_ route: AppRoute, animated: Bool = true) {
        guard let navigation = selectedViewController as? UINavigationController else { return }
        push(route, on: navigation, animated: animated)
    }

    private func push(_ route: AppRoute, on navigation: UINavigationController, animated: Bool = true) {
        // Ignore a second activation while UIKit is already transitioning. No gesture delegate override.
        guard navigation.transitionCoordinator == nil else { return }
        let target = makeHost(AnyView(RouteView(route: route)), navigation: navigation)
        target.route = route
        if case .forum = route { target.forumChromeProgress = 0 }
        target.hidesBottomBarWhenPushed = NativeNavigationPolicy.hidesBottomBar(
            isRoot: false, regularWidth: traitCollection.horizontalSizeClass == .regular)
        navigation.pushViewController(target, animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    func resetStacks() {
        for navigation in stacks {
            navigation.dismiss(animated: false)
            navigation.popToRootViewController(animated: false)
        }
    }

    private func makeHost(_ content: AnyView, navigation: UINavigationController) -> TiebaHostingController {
        let root = HostedTiebaPage(content: content)
            .environment(appState)
            .environment(\.openTiebaRoute, { [weak self, weak navigation] route in
                guard let self, let navigation else { return }
                self.push(route, on: navigation)
            })
        return TiebaHostingController(rootView: AnyView(root))
    }
}

@MainActor
final class TiebaNavigationController: UINavigationController, UINavigationControllerDelegate {
    private let bottomBarFade = NativeTabBarFadeCoordinator()

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        registerForTraitChanges([UITraitHorizontalSizeClass.self]) { (controller: TiebaNavigationController, _) in
            controller.updateBottomBarPolicy()
        }
    }

    private func updateBottomBarPolicy() {
        let regular = traitCollection.horizontalSizeClass == .regular
        for (index, controller) in viewControllers.enumerated() {
            controller.hidesBottomBarWhenPushed = NativeNavigationPolicy.hidesBottomBar(
                isRoot: index == 0, regularWidth: regular)
        }
        bottomBarFade.settle(in: self)
    }

    override var childForStatusBarStyle: UIViewController? { topViewController }

    func syncBottomBarVisibility() { bottomBarFade.settle(in: self) }

    func navigationController(_ navigationController: UINavigationController,
                              willShow viewController: UIViewController, animated: Bool) {
        (viewController as? TiebaHostingController)?.applyNavigationChrome()
        bottomBarFade.prepare(in: self, showing: viewController, animated: animated)
    }

    func navigationController(_ navigationController: UINavigationController,
                              didShow viewController: UIViewController, animated: Bool) {
        bottomBarFade.settle(in: self)
        (viewController as? TiebaHostingController)?.applyNavigationChrome()
    }
}

@MainActor
final class TiebaHostingController: UIHostingController<AnyView> {
    var route: AppRoute?
    var forumChromeProgress: CGFloat?

    override var preferredStatusBarStyle: UIStatusBarStyle {
        if let progress = forumChromeProgress, progress < 0.5 { return .lightContent }
        return super.preferredStatusBarStyle
    }

    func applyNavigationChrome() {
        guard let navigationController, navigationController.topViewController === self else { return }
        guard let progress = forumChromeProgress else {
            navigationController.navigationBar.tintColor = .label
            setNeedsStatusBarAppearanceUpdate()
            return
        }
        let appearance = UINavigationBarAppearance()
        if progress >= 1 {
            appearance.configureWithDefaultBackground()
        } else {
            appearance.configureWithTransparentBackground()
            appearance.backgroundColor = UIColor.systemBackground.withAlphaComponent(progress * 0.9)
        }
        let tint = UIColor { traits in
            let label = UIColor.label.resolvedColor(with: traits)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            label.getRed(&r, green: &g, blue: &b, alpha: &a)
            return UIColor(red: 1 + (r - 1) * progress, green: 1 + (g - 1) * progress,
                           blue: 1 + (b - 1) * progress, alpha: 1)
        }
        appearance.titleTextAttributes = [.foregroundColor: tint]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationController.navigationBar.tintColor = tint
        setNeedsStatusBarAppearanceUpdate()
        navigationController.setNeedsStatusBarAppearanceUpdate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.backButtonDisplayMode = .minimal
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
