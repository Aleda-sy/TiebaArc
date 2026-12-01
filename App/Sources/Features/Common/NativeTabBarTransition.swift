import UIKit

/// UIKit owns the glass surface and its animation; never fade the tab bar's alpha.
@MainActor
final class NativeTabBarTransitionCoordinator {
    private var generation = 0
    private var deferredRevealTicket: Int?
    private let appearance = NativeTabBarAppearanceRetention()

    func recordRootAppearance(in navigation: UINavigationController) {
        guard #available(iOS 26, *), navigation.viewControllers.count == 1,
              navigation.traitCollection.horizontalSizeClass == .compact,
              let container = navigation.tabBarController,
              container.selectedViewController === navigation, !container.isTabBarHidden,
              let window = container.tabBar.window,
              TabBarBackdropSampler.isBottomHorizontalBar(
                  barFrame: container.tabBar.convert(container.tabBar.bounds, to: window),
                  in: window.bounds) else {
            appearance.invalidate()
            return
        }
        appearance.invalidate()
        let style = navigation.traitCollection.userInterfaceStyle
        appearance.remember(shouldDeferReveal: TabBarBackdropSampler.shouldDeferReveal(for: container.tabBar, interfaceStyle: style))
    }

    func invalidateAppearance() {
        generation += 1
        deferredRevealTicket = nil
        appearance.invalidate()
    }

    func didShow(in navigation: UINavigationController) {
        if let ticket = deferredRevealTicket, ticket == generation,
           navigation.topViewController === navigation.viewControllers.first {
            completeDeferredReveal(in: navigation, ticket: ticket)
            return
        }
        settle(in: navigation)
        if navigation.topViewController === navigation.viewControllers.first {
            appearance.invalidate()
        }
    }

    private func keepsPersistentBar(in navigation: UINavigationController, container: UITabBarController) -> Bool {
        navigation.traitCollection.horizontalSizeClass == .regular ||
        TabBarBackdropSampler.isVerticalSideBar(bounds: container.tabBar.bounds)
    }

    func prepare(in navigation: UINavigationController, showing target: UIViewController, animated: Bool) {
        guard let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        generation += 1
        deferredRevealTicket = nil
        let ticket = generation
        let isRoot = target === navigation.viewControllers.first
        let persistent = keepsPersistentBar(in: navigation, container: container)
        let hidden = NativeNavigationPolicy.hidesBottomBar(
            isRoot: isRoot,
            regularWidth: persistent)
        guard #available(iOS 18, *) else { return }
        guard animated, let transition = navigation.transitionCoordinator else {
            container.setTabBarHidden(hidden, animated: false)
            return
        }
        if hidden {
            container.setTabBarHidden(true, animated: !UIAccessibility.isReduceMotionEnabled)
            transition.animate(alongsideTransition: nil) { [weak self, weak navigation] _ in
                guard let self, self.generation == ticket, let navigation else { return }
                self.settle(in: navigation)
            }
            return
        }
        // When returning to a bright backdrop, revealing the tab bar while the dark
        // detail view still covers most of the screen causes iOS 26 Liquid Glass to
        // sample black and stall in dark charcoal for ~0.35s. Reveal on the next
        // runloop pass after pop completes so the first glass frame samples bright content.
        if #available(iOS 26, *), !hidden, isRoot, !persistent, appearance.shouldDeferReveal {
            deferredRevealTicket = ticket
            transition.animate(alongsideTransition: nil) { [weak self, weak navigation] context in
                guard let self, self.generation == ticket, let navigation else { return }
                if context.isCancelled {
                    self.deferredRevealTicket = nil
                    self.settle(in: navigation)
                } else {
                    self.completeDeferredReveal(in: navigation, ticket: ticket)
                }
            }
            return
        }
        container.setTabBarHidden(hidden, animated: !UIAccessibility.isReduceMotionEnabled)
        transition.animate(alongsideTransition: nil) { [weak self, weak navigation] _ in
            guard let self, self.generation == ticket, let navigation else { return }
            self.settle(in: navigation)
        }
        transition.notifyWhenInteractionChanges { [weak self, weak navigation] context in
            guard let self, self.generation == ticket, let navigation else { return }
            self.handleInteractionChange(isCancelled: context.isCancelled, in: navigation)
        }
    }

    func handleInteractionChange(isCancelled: Bool, in navigation: UINavigationController) {
        guard isCancelled, #available(iOS 18, *),
              let container = navigation.tabBarController,
              container.selectedViewController === navigation,
              !keepsPersistentBar(in: navigation, container: container),
              !container.isTabBarHidden else { return }
        container.setTabBarHidden(true, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func completeDeferredReveal(in navigation: UINavigationController, ticket: Int) {
        guard deferredRevealTicket == ticket else { return }
        deferredRevealTicket = nil
        DispatchQueue.main.async { [weak self, weak navigation] in
            guard let self, self.generation == ticket,
                  #available(iOS 18, *), let navigation,
                  let container = navigation.tabBarController,
                  container.selectedViewController === navigation,
                  navigation.topViewController === navigation.viewControllers.first else { return }
            self.appearance.invalidate()
            let hidden = NativeNavigationPolicy.hidesBottomBar(
                isRoot: true,
                regularWidth: self.keepsPersistentBar(in: navigation, container: container))
            if container.isTabBarHidden != hidden {
                container.setTabBarHidden(hidden, animated: !hidden && !UIAccessibility.isReduceMotionEnabled)
            }
        }
    }

    func settle(in navigation: UINavigationController) {
        guard #available(iOS 18, *), let container = navigation.tabBarController,
              container.selectedViewController === navigation else { return }
        let hidden = NativeNavigationPolicy.hidesBottomBar(
            isRoot: navigation.topViewController === navigation.viewControllers.first,
            regularWidth: keepsPersistentBar(in: navigation, container: container))
        if container.isTabBarHidden != hidden {
            container.setTabBarHidden(hidden, animated: false)
        }
    }
}

/// Remembers whether the root tab bar sat over a contrasting backdrop before push.
@MainActor
final class NativeTabBarAppearanceRetention {
    private(set) var shouldDeferReveal = false

    func remember(shouldDeferReveal: Bool) {
        self.shouldDeferReveal = shouldDeferReveal
    }

    func invalidate() {
        shouldDeferReveal = false
    }
}

/// UIKit exposes configured appearance/traits, not the glass's resolved backdrop
/// brightness. Capture only 32x8 pixels from the visible root's bar region once,
/// before push, without reading private subviews or retaining a screenshot.
@MainActor
enum TabBarBackdropSampler {
    static func isVerticalSideBar(bounds: CGRect) -> Bool {
        bounds.width > 0 && bounds.height > bounds.width
    }

    static func isBottomHorizontalBar(barFrame: CGRect, in windowBounds: CGRect) -> Bool {
        guard barFrame.width > 0, barFrame.height > 0,
              windowBounds.width > 0, windowBounds.height > 0 else { return false }
        return barFrame.width > barFrame.height * 1.5 &&
               barFrame.maxY >= windowBounds.maxY - 24 &&
               barFrame.minY >= windowBounds.midY
    }

    static func sampleRegion(for barFrame: CGRect, in windowBounds: CGRect, bottomSafeArea: CGFloat) -> CGRect? {
        guard isBottomHorizontalBar(barFrame: barFrame, in: windowBounds) else { return nil }
        let visible = barFrame.intersection(windowBounds)
        guard visible.width > 0, visible.height > 0 else { return nil }
        let trimBottom = min(max(0, bottomSafeArea), max(0, visible.height - 20))
        let pillBand = CGRect(x: visible.minX, y: visible.minY,
                              width: visible.width, height: visible.height - trimBottom)
        let region = pillBand.insetBy(dx: pillBand.width * 0.08, dy: pillBand.height * 0.16)
        return (region.width > 0 && region.height > 0) ? region : nil
    }

    static func shouldDeferReveal(for bar: UITabBar, interfaceStyle: UIUserInterfaceStyle) -> Bool {
        guard let window = bar.window, !bar.isHidden, bar.bounds.width > 0 else { return false }
        let barFrame = bar.convert(bar.bounds, to: window)
        guard let region = sampleRegion(for: barFrame, in: window.bounds, bottomSafeArea: bar.safeAreaInsets.bottom) else {
            return false
        }
        let size = CGSize(width: 32, height: 8)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var rendered = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.scaleBy(x: size.width / region.width, y: size.height / region.height)
            context.translateBy(x: -region.minX, y: -region.minY)
            rendered = window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        return rendered ? shouldDeferReveal(for: image, interfaceStyle: interfaceStyle) : false
    }

    static func shouldDeferReveal(for image: UIImage, interfaceStyle: UIUserInterfaceStyle) -> Bool {
        guard let cgImage = image.cgImage else { return false }
        let width = cgImage.width, height = cgImage.height
        guard width > 0, height > 0 else { return false }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drew = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return false }
        // Quantiles reject minority icon/label pixels and catch partially-bright photo backdrops.
        var luminance: [Double] = []
        for offset in stride(from: 0, to: pixels.count, by: 4) where pixels[offset + 3] > 127 {
            luminance.append((0.2126 * Double(pixels[offset]) +
                              0.7152 * Double(pixels[offset + 1]) +
                              0.0722 * Double(pixels[offset + 2])) / 255)
        }
        guard !luminance.isEmpty else { return false }
        luminance.sort()
        let p25 = luminance[luminance.count / 4]
        let median = luminance[luminance.count / 2]
        let p75 = luminance[(luminance.count * 3) / 4]
        switch interfaceStyle {
        case .light:
            // Detail view is white; defer if root tab bar sits over a dark/rich image.
            return median <= 0.72 || p25 <= 0.60
        case .dark, .unspecified:
            // Detail view is pitch black; defer if root tab bar sits over a bright or mixed-bright image
            // (pure dark tabs measure median ~0.10-0.16, p75 ~0.20-0.25; mixed photos start ~0.35+).
            return median >= 0.26 || p75 >= 0.36
        @unknown default:
            return median >= 0.26 || p75 >= 0.36
        }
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
