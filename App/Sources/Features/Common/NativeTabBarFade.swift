import SwiftUI
import UIKit

enum NativeTabBarFade {
    private static func ease(_ value: CGFloat) -> CGFloat {
        let fraction = min(1, max(0, value))
        return fraction * fraction * (3 - 2 * fraction)
    }

    // Keep the native bar out of the departing page until almost all of it is revealed.
    static func returnAlpha(progress: CGFloat) -> CGFloat { ease((progress - 0.82) / 0.14) }
    static func replyAlpha(returnProgress: CGFloat) -> CGFloat { 1 - ease(returnProgress / 0.22) }
    static func pushAlpha(progress: CGFloat) -> CGFloat { 1 - ease(progress / 0.18) }
    static func arrivingReplyAlpha(pushProgress: CGFloat) -> CGFloat { ease((pushProgress - 0.25) / 0.20) }

    static func finalAlpha(showingRoot: Bool, regularWidth: Bool) -> CGFloat {
        showingRoot || regularWidth ? 1 : 0
    }

    static func settlingAlpha(from: CGFloat, to: CGFloat, progress: CGFloat) -> CGFloat {
        from + (to - from) * ease(progress)
    }
}

@MainActor
@Observable
final class PageBottomBarTransition {
    var opacity: CGFloat = 1
    var offset: CGFloat = 0

    func show() { opacity = 1; offset = 0 }
}

private struct PageBottomBarTransitionKey: EnvironmentKey {
    static let defaultValue: PageBottomBarTransition? = nil
}

extension EnvironmentValues {
    var pageBottomBarTransition: PageBottomBarTransition? {
        get { self[PageBottomBarTransitionKey.self] }
        set { self[PageBottomBarTransitionKey.self] = newValue }
    }
}

/// Opacity/offset preserve the inset and the reply controls' identity throughout a pop.
struct PageReplyTransitionSurface<Content: View>: View {
    @Environment(\.pageBottomBarTransition) private var state
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .opacity(Double(state?.opacity ?? 1))
            .offset(y: state?.offset ?? 0)
            .allowsHitTesting((state?.opacity ?? 1) > 0.99)
            .accessibilityHidden((state?.opacity ?? 1) < 0.5)
    }
}

/// Coordinates only public bar properties. UIKit owns its hierarchy and pop gesture.
@MainActor
final class NativeTabBarFadeCoordinator: NSObject {
    private weak var bar: UITabBar?
    private weak var page: PageBottomBarTransition?
    private var transition: UIViewControllerTransitionCoordinator?
    private var displayLink: CADisplayLink?
    private var returning = false
    private var started: CFTimeInterval = 0
    private var duration: CFTimeInterval = 0
    private var progress: CGFloat = 0
    private var generation = 0
    private var settling: (from: CGFloat, to: CGFloat, started: CFTimeInterval, duration: CFTimeInterval)?

    func prepare(in navigation: UINavigationController, showing target: UIViewController, animated: Bool) {
        stopTracking()
        generation += 1
        guard let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        bar = container.tabBar
        let regular = navigation.traitCollection.horizontalSizeClass == .regular
        returning = target === navigation.viewControllers.first
        guard !regular, animated, let transition = navigation.transitionCoordinator else {
            settle(in: navigation)
            return
        }
        let from = transition.viewController(forKey: .from)
        let fromRoot = from === navigation.viewControllers.first
        guard returning || fromRoot else { settle(in: navigation); return }
        self.transition = transition
        page = ((returning ? from : target) as? TiebaHostingController)?.bottomBarTransition
        started = CACurrentMediaTime()
        duration = max(0.01, transition.transitionDuration)
        progress = 0
        render(progress: 0)
        let link = CADisplayLink(target: self, selector: #selector(update))
        displayLink = link
        link.add(to: .main, forMode: .common)
        let ticket = generation
        transition.animate(alongsideTransition: nil) { [weak self, weak navigation] _ in
            guard let self, self.generation == ticket, let navigation else { return }
            self.settle(in: navigation)
        }
        transition.notifyWhenInteractionChanges { [weak self] context in
            guard let self, self.generation == ticket else { return }
            let remaining = context.isCancelled ? context.percentComplete : 1 - context.percentComplete
            self.settling = (self.progress, context.isCancelled ? 0 : 1,
                             CACurrentMediaTime(), max(0.08, context.transitionDuration * Double(remaining)))
        }
    }

    @objc private func update() {
        if let settling {
            let fraction = CGFloat((CACurrentMediaTime() - settling.started) / settling.duration)
            progress = NativeTabBarFade.settlingAlpha(from: settling.from, to: settling.to, progress: fraction)
        } else if let transition, transition.isInteractive {
            progress = transition.percentComplete
        } else {
            progress = min(1, CGFloat((CACurrentMediaTime() - started) / duration))
        }
        render(progress: progress)
    }

    private func render(progress: CGFloat) {
        guard let bar else { return }
        let alpha = returning ? NativeTabBarFade.returnAlpha(progress: progress)
                              : NativeTabBarFade.pushAlpha(progress: progress)
        let replyAlpha = returning ? NativeTabBarFade.replyAlpha(returnProgress: progress)
                                   : NativeTabBarFade.arrivingReplyAlpha(pushProgress: progress)
        page?.opacity = replyAlpha
        page?.offset = UIAccessibility.isReduceMotionEnabled ? 0 : 14 * (1 - replyAlpha)
        apply(alpha: alpha, to: bar)
    }

    private func apply(alpha: CGFloat, to bar: UITabBar) {
        // iOS 26 installs a separate linear layer animation after willShow.
        bar.layer.removeAnimation(forKey: "opacity")
        UIView.performWithoutAnimation {
            bar.alpha = alpha
            if UIAccessibility.isReduceMotionEnabled {
                bar.transform = .identity
            } else {
                let scale = 0.97 + 0.03 * alpha
                bar.transform = CGAffineTransform(translationX: 0, y: 14 * (1 - alpha))
                    .scaledBy(x: scale, y: scale)
            }
        }
    }

    func settle(in navigation: UINavigationController) {
        page?.show()
        stopTracking()
        (navigation.topViewController as? TiebaHostingController)?.bottomBarTransition.show()
        guard let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        let alpha = NativeTabBarFade.finalAlpha(
            showingRoot: navigation.topViewController === navigation.viewControllers.first,
            regularWidth: navigation.traitCollection.horizontalSizeClass == .regular)
        apply(alpha: alpha, to: container.tabBar)
        UIView.performWithoutAnimation { container.tabBar.transform = .identity }
    }

    private func stopTracking() {
        displayLink?.invalidate()
        displayLink = nil
        transition = nil
        page = nil
        settling = nil
    }
}
