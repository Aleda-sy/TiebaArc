import UIKit

/// UIKit owns the glass surface and its animation; never fade the tab bar's alpha.
@MainActor
final class NativeTabBarTransitionCoordinator {
    private var generation = 0

    func prepare(in navigation: UINavigationController, showing target: UIViewController, animated: Bool) {
        guard let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        generation += 1
        let ticket = generation
        let hidden = NativeNavigationPolicy.hidesBottomBar(
            isRoot: target === navigation.viewControllers.first,
            regularWidth: navigation.traitCollection.horizontalSizeClass == .regular)
        guard #available(iOS 18, *) else { return }
        guard animated, let transition = navigation.transitionCoordinator else {
            container.setTabBarHidden(hidden, animated: false)
            return
        }
        transition.animate(alongsideTransition: { _ in
            container.setTabBarHidden(hidden, animated: true)
        }) { [weak self, weak navigation] _ in
            guard let self, self.generation == ticket, let navigation else { return }
            self.settle(in: navigation)
        }
        transition.notifyWhenInteractionChanges { [weak self, weak navigation] context in
            guard let self, self.generation == ticket, let navigation, context.isCancelled,
                  container.selectedViewController === navigation else { return }
            let from = context.viewController(forKey: .from)
            let wasHidden = NativeNavigationPolicy.hidesBottomBar(
                isRoot: from === navigation.viewControllers.first,
                regularWidth: navigation.traitCollection.horizontalSizeClass == .regular)
            container.setTabBarHidden(wasHidden, animated: true)
        }
    }

    func settle(in navigation: UINavigationController) {
        guard #available(iOS 18, *), let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        container.setTabBarHidden(NativeNavigationPolicy.hidesBottomBar(
            isRoot: navigation.topViewController === navigation.viewControllers.first,
            regularWidth: navigation.traitCollection.horizontalSizeClass == .regular), animated: false)
    }
}

@MainActor
final class NativeTabCrossfade: NSObject, UIViewControllerAnimatedTransitioning {
    static func duration(reduceMotion: Bool) -> TimeInterval { reduceMotion ? 0 : 0.16 }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        Self.duration(reduceMotion: UIAccessibility.isReduceMotionEnabled)
    }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let destination = context.view(forKey: .to),
              let controller = context.viewController(forKey: .to) else {
            context.completeTransition(false)
            return
        }
        destination.frame = context.finalFrame(for: controller)
        context.containerView.addSubview(destination)
        destination.alpha = 0
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0,
                       options: [.curveEaseInOut, .allowUserInteraction]) {
            destination.alpha = 1
        } completion: { _ in
            destination.alpha = 1
            if context.transitionWasCancelled { destination.removeFromSuperview() }
            context.completeTransition(!context.transitionWasCancelled)
        }
    }
}
