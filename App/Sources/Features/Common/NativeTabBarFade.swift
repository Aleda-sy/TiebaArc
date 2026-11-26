import UIKit

enum NativeTabBarFade {
    static func returnAlpha(progress: CGFloat) -> CGFloat {
        let fraction = min(1, max(0, (progress - 0.25) / 0.75))
        return fraction * fraction * (3 - 2 * fraction)
    }

    static func finalAlpha(showingRoot: Bool, regularWidth: Bool) -> CGFloat {
        showingRoot || regularWidth ? 1 : 0
    }

    static func settlingAlpha(from: CGFloat, to: CGFloat, progress: CGFloat) -> CGFloat {
        let fraction = min(1, max(0, progress))
        let eased = fraction * fraction * (3 - 2 * fraction)
        return from + (to - from) * eased
    }
}

/// Only coordinates native bar opacity. UIKit still owns layout, pushes and the pop gesture.
@MainActor
final class NativeTabBarFadeCoordinator: NSObject {
    private weak var bar: UITabBar?
    private var coordinator: UIViewControllerTransitionCoordinator?
    private var displayLink: CADisplayLink?
    private var generation = 0
    private var settling: (from: CGFloat, to: CGFloat, started: CFTimeInterval, duration: CFTimeInterval)?

    func prepare(in navigation: UINavigationController, showing target: UIViewController, animated: Bool) {
        stopTracking()
        generation += 1
        guard let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        let bar = container.tabBar
        self.bar = bar
        let regular = navigation.traitCollection.horizontalSizeClass == .regular
        let returning = target === navigation.viewControllers.first
        let finalAlpha = NativeTabBarFade.finalAlpha(showingRoot: returning, regularWidth: regular)
        guard !regular, animated, let transition = navigation.transitionCoordinator else {
            applyImmediateAlpha(finalAlpha, to: bar)
            return
        }
        let fromRoot = transition.viewController(forKey: .from) === navigation.viewControllers.first
        guard returning || fromRoot else { applyImmediateAlpha(0, to: bar); return }
        let ticket = generation
        // iOS 26 restores tab-bar visibility as soon as an interactive pop begins.
        // Gate that first frame before the coordinator starts rendering the transition.
        applyImmediateAlpha(returning ? 0 : 1, to: bar)
        let interactiveReturn = returning && transition.isInteractive
        if interactiveReturn {
            coordinator = transition
            let link = CADisplayLink(target: self, selector: #selector(updateInteractiveAlpha))
            displayLink = link
            link.add(to: .main, forMode: .common)
        }
        transition.animate(alongsideTransition: { _ in
            if !interactiveReturn {
                if returning {
                    UIView.animateKeyframes(withDuration: transition.transitionDuration, delay: 0,
                                            options: [.beginFromCurrentState, .calculationModeCubic]) {
                        UIView.addKeyframe(withRelativeStartTime: 0.25, relativeDuration: 0.75) {
                            bar.alpha = 1
                        }
                    }
                } else {
                    bar.alpha = 0
                }
            }
        }, completion: { [weak self, weak navigation] _ in
            guard let self, self.generation == ticket, let navigation else { return }
            self.settle(in: navigation)
        })
        transition.notifyWhenInteractionChanges { [weak self, weak bar] context in
            guard let self, self.generation == ticket, let bar else { return }
            // Continue from the last finger-driven opacity, including cancellation at 40%.
            let destination: CGFloat = context.isCancelled ? (fromRoot ? 1 : 0) : finalAlpha
            let remaining = context.isCancelled ? context.percentComplete : 1 - context.percentComplete
            let duration = max(0.08, context.transitionDuration * Double(remaining))
            if interactiveReturn {
                self.settling = (bar.alpha, destination, CACurrentMediaTime(), duration)
                return
            }
            UIView.animate(withDuration: duration,
                           delay: 0, options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction]) {
                bar.alpha = destination
            }
        }
    }

    @objc private func updateInteractiveAlpha() {
        guard let bar else { return }
        if let settling {
            let progress = CGFloat((CACurrentMediaTime() - settling.started) / settling.duration)
            applyImmediateAlpha(NativeTabBarFade.settlingAlpha(from: settling.from, to: settling.to,
                                                               progress: progress), to: bar)
        } else if let coordinator, coordinator.isInteractive {
            applyImmediateAlpha(NativeTabBarFade.returnAlpha(progress: coordinator.percentComplete), to: bar)
        }
    }

    private func applyImmediateAlpha(_ alpha: CGFloat, to bar: UITabBar) {
        // UIKit adds its own linear opacity animation after willShow. Its presentation
        // opacity otherwise ignores our model alpha during an interactive transition.
        bar.layer.removeAnimation(forKey: "opacity")
        UIView.performWithoutAnimation { bar.alpha = alpha }
    }

    func settle(in navigation: UINavigationController) {
        stopTracking()
        guard let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        applyImmediateAlpha(NativeTabBarFade.finalAlpha(
            showingRoot: navigation.topViewController === navigation.viewControllers.first,
            regularWidth: navigation.traitCollection.horizontalSizeClass == .regular), to: container.tabBar)
    }

    private func stopTracking() {
        displayLink?.invalidate()
        displayLink = nil
        coordinator = nil
        settling = nil
    }
}
