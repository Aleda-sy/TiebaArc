import SwiftUI
import UIKit

enum PromotionCapability {
    static func supports(idiom: UIUserInterfaceIdiom, maximumFramesPerSecond: Int) -> Bool {
        idiom == .phone && maximumFramesPerSecond >= 120
    }

    @MainActor
    static var isCurrentDeviceSupported: Bool {
        guard let scene = currentWindowScene else { return false }
        return supports(idiom: UIDevice.current.userInterfaceIdiom,
                        maximumFramesPerSecond: scene.screen.maximumFramesPerSecond)
    }

    @MainActor
    static var showsSetting: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-p59ForcePromotion") {
            return true
        }
        #endif
        return isCurrentDeviceSupported
    }

    @MainActor
    static var currentWindowScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive })
            ?? scenes.first
    }
}

enum HighRefreshRatePolicy {
    static func shouldRun(enabled: Bool, isForeground: Bool, isSupported: Bool) -> Bool {
        enabled && isForeground && isSupported
    }

    static var frameRateRange: CAFrameRateRange {
        CAFrameRateRange(minimum: 120, maximum: 120, preferred: 120)
    }
}

@available(iOS 18.0, *)
@MainActor
enum HighRefreshRateUpdateLinkFactory {
    /// UIKit rejects continuous updates unless the link owns at least one phase action.
    static func make(windowScene: UIWindowScene) -> UIUpdateLink {
        let link = UIUpdateLink(windowScene: windowScene) { _, _ in }
        link.requiresContinuousUpdates = true
        link.preferredFrameRateRange = HighRefreshRatePolicy.frameRateRange
        return link
    }
}

@MainActor
final class HighRefreshRateController {
    /// Requests scene-wide continuous 120Hz updates. iOS retains final authority
    /// and may still lower the cadence for power, thermal, or accessibility reasons.
    private var legacyDisplayLink: CADisplayLink?
    private var updateLinkStorage: AnyObject?

    func update(enabled: Bool, scenePhase: ScenePhase) {
        let shouldRun = HighRefreshRatePolicy.shouldRun(
            enabled: enabled,
            isForeground: scenePhase == .active,
            isSupported: PromotionCapability.isCurrentDeviceSupported
        )
        guard shouldRun else {
            stop()
            return
        }
        startIfNeeded()
    }

    func stop() {
        legacyDisplayLink?.invalidate()
        legacyDisplayLink = nil
        if #available(iOS 18.0, *) {
            (updateLinkStorage as? UIUpdateLink)?.isEnabled = false
            updateLinkStorage = nil
        }
    }

    private func startIfNeeded() {
        if #available(iOS 18.0, *) {
            guard updateLinkStorage == nil else { return }
            guard let scene = PromotionCapability.currentWindowScene else { return }
            let link = HighRefreshRateUpdateLinkFactory.make(windowScene: scene)
            link.isEnabled = true
            updateLinkStorage = link
        } else {
            guard legacyDisplayLink == nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(displayLinkTick(_:)))
            link.preferredFrameRateRange = HighRefreshRatePolicy.frameRateRange
            link.add(to: .main, forMode: .common)
            legacyDisplayLink = link
        }
    }

    @objc private func displayLinkTick(_ link: CADisplayLink) {}
}
