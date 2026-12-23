import SwiftUI
import UIKit

/// Idempotent completion gate for the two independent Hero animations.
struct PhotoHeroTransitionState {
    private var settleCompleted: Bool
    private var backdropCompleted = false
    private var settleCancellation: Bool?
    private(set) var finalCancellation: Bool?
    private(set) var isFinished = false

    init(interactive: Bool) {
        settleCompleted = !interactive
    }

    mutating func beginSettle(cancelled: Bool) {
        guard !isFinished else { return }
        settleCancellation = cancelled
    }

    mutating func markBackdropCompleted() -> Bool {
        guard !isFinished else { return false }
        backdropCompleted = true
        return finishIfReady()
    }

    mutating func markSettleCompleted() -> Bool {
        guard !isFinished else { return false }
        settleCompleted = true
        return finishIfReady()
    }

    mutating func forceFinish(defaultCancellation: Bool) -> Bool {
        guard !isFinished else { return false }
        finalCancellation = settleCancellation ?? defaultCancellation
        isFinished = true
        return true
    }

    private mutating func finishIfReady() -> Bool {
        guard settleCompleted, backdropCompleted, !isFinished else { return false }
        finalCancellation = settleCancellation
        isFinished = true
        return true
    }
}

enum PhotoHeroWatchdogPolicy {
    /// A watchdog finishes the intended transition when UIKit drops a callback.
    static func defaultCancellation(presenting: Bool) -> Bool { false }
}

enum PhotoHeroPresentationPolicy {
    /// A cancelled presentation never becomes a usable viewer session. Release
    /// the presenter reference so the page can request a clean presentation later.
    static func shouldCloseSession(presenting: Bool, cancelled: Bool) -> Bool {
        presenting && cancelled
    }
}

extension View {
    /// One stable presenter per page; image rows only register their live source bounds.
    func photoViewer(presentation: Binding<PhotoPresentation?>,
                     transition: PhotoTransitionState) -> some View {
        background(PhotoModalPresenter(presentation: presentation, transition: transition)
            .frame(width: 0, height: 0))
    }
}

private struct PhotoModalPresenter: UIViewControllerRepresentable {
    @Binding var presentation: PhotoPresentation?
    let transition: PhotoTransitionState

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.update(item: presentation, transition: transition) {
            transition.end()
            presentation = nil
        }
    }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.close()
    }

    final class Controller: UIViewController {
        private var pending: PhotoPresentation?
        private var state: PhotoTransitionState?
        private var onClosed: () -> Void = {}
        private var modal: PhotoModalController?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
        }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); presentIfReady() }
        override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); presentIfReady() }

        func update(item: PhotoPresentation?, transition: PhotoTransitionState, onClosed: @escaping () -> Void) {
            pending = item
            state = transition
            self.onClosed = onClosed
            if item == nil { close() } else { presentIfReady() }
        }

        func close() {
            pending = nil
            state?.end()
            guard let modal else { return }
            modal.closeRequested = true
            guard !modal.isBeingDismissed else { return }
            modal.dismiss(animated: false) { [weak self, weak modal] in
                guard let modal else { return }
                self?.finishSession(for: modal)
            }
        }

        private func finishSession(for modal: PhotoModalController) {
            guard self.modal === modal else { return }
            self.modal = nil
            pending = nil
            onClosed()
        }

        private func presentIfReady() {
            guard viewIfLoaded?.window != nil, modal == nil, let item = pending, let state else { return }
            var presenter: UIViewController = self
            while let parent = presenter.parent { presenter = parent }
            guard presenter.presentedViewController == nil, !presenter.isBeingDismissed else { return }
            let modal = PhotoModalController(presentation: item, sourceState: state)
            modal.onClosed = { [weak self, weak modal] in
                guard let modal else { return }
                self?.finishSession(for: modal)
            }
            self.modal = modal
            presenter.present(modal, animated: true)
        }
    }
}

@MainActor
private final class PhotoModalController: UIViewController {
    let presentation: PhotoPresentation
    let sourceState: PhotoTransitionState
    let hero = PhotoHeroTransition()
    weak var pager: PhotoPagerController?
    var onClosed: () -> Void = {}
    var closeRequested = false
    private var host: UIHostingController<NativePhotoViewer>?

    init(presentation: PhotoPresentation, sourceState: PhotoTransitionState) {
        self.presentation = presentation
        self.sourceState = sourceState
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .custom
        modalPresentationCapturesStatusBarAppearance = true
        overrideUserInterfaceStyle = .dark
        hero.modal = self
        transitioningDelegate = hero
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let content = NativePhotoViewer(initialItems: presentation.gallery.items,
                                        initialIndex: presentation.gallery.index, context: presentation.context,
                                        onSelection: { [weak self] id in self?.sourceState.select(photoID: id) },
                                        onClose: { [weak self] in self?.dismiss(animated: true) },
                                        onPagerReady: { [weak self] pager in self?.pager = pager },
                                        onDismissPan: { [weak self] pan in
                                            self?.hero.handle(pan) ?? .cancelled
                                        },
                                        showsBackground: false)
        let host = UIHostingController(rootView: content)
        self.host = host
        addChild(host)
        host.view.frame = view.bounds
        host.view.backgroundColor = .clear
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        hero.invalidate()
    }

    var selectedItem: PicViewItem? { pager?.currentItem ?? presentation.gallery.selected }
}

private final class PhotoPresentationController: UIPresentationController {
    override var shouldRemovePresentersView: Bool { false }
    override var frameOfPresentedViewInContainerView: CGRect { containerView?.bounds ?? .zero }
    override func containerViewWillLayoutSubviews() {
        super.containerViewWillLayoutSubviews()
        presentedView?.frame = frameOfPresentedViewInContainerView
    }
}

@MainActor
private final class PhotoHeroTransition: NSObject, UIViewControllerTransitioningDelegate {
    weak var modal: PhotoModalController?
    private var interaction: UIPercentDrivenInteractiveTransition?
    private var animator: PhotoHeroAnimator?
    private var interactionResolved = false
    private var interactionCancelled = false
    private var isObserving = false

    override init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sceneWillResign),
                           name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(sceneDidEnterBackground),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        isObserving = true
    }

    func invalidate() {
        guard isObserving else { return }
        NotificationCenter.default.removeObserver(self)
        isObserving = false
    }

    /// UIKit may suspend animation callbacks while the scene leaves the foreground.
    /// Resolve the transition immediately instead of leaving an invisible modal behind.
    func interrupt() {
        var shouldCancel = animator?.presenting == true
        if interaction != nil {
            shouldCancel = interactionResolved ? interactionCancelled : true
        }
        if let interaction {
            if shouldCancel { interaction.cancel() } else { interaction.finish() }
        }
        interaction = nil
        // The animator's idempotent gate owns the single context completion call.
        animator?.interrupt(cancelled: shouldCancel)
    }

    @objc private func sceneWillResign() {
        interrupt()
    }

    @objc private func sceneDidEnterBackground() {
        interrupt()
    }

    func presentationController(forPresented presented: UIViewController,
                                presenting: UIViewController?, source: UIViewController) -> UIPresentationController? {
        PhotoPresentationController(presentedViewController: presented, presenting: presenting)
    }
    func animationController(forPresented presented: UIViewController, presenting: UIViewController,
                             source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        let animator = PhotoHeroAnimator(modal: modal, presenting: true, interactive: false)
        animator.onComplete = { [weak self, weak animator] cancelled in
            guard let animator, self?.animator === animator else { return }
            self?.animator = nil
            if PhotoHeroPresentationPolicy.shouldCloseSession(
                presenting: true,
                cancelled: cancelled
            ) {
                self?.modal?.onClosed()
            }
        }
        self.animator = animator
        return animator
    }
    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        let animator = PhotoHeroAnimator(modal: modal, presenting: false, interactive: interaction != nil)
        animator.onComplete = { [weak self] cancelled in
            guard let self else { return }
            self.interaction = nil
            self.animator = nil
            if !cancelled { self.modal?.onClosed() }
            else if let modal = self.modal, modal.closeRequested {
                // The SwiftUI owner may disappear during a drag which subsequently cancels.
                DispatchQueue.main.async {
                    modal.dismiss(animated: false, completion: modal.onClosed)
                }
            }
        }
        self.animator = animator
        return animator
    }
    func interactionControllerForDismissal(using animator: UIViewControllerAnimatedTransitioning) -> UIViewControllerInteractiveTransitioning? {
        interaction
    }

    func handle(_ pan: UIPanGestureRecognizer) -> PhotoDismissResolution {
        guard let modal else { return .cancelled }
        let translation = pan.translation(in: modal.view)
        let progress = min(0.95, max(0.001, translation.y / max(1, modal.view.bounds.height * 0.65)))
        switch pan.state {
        case .began:
            guard !modal.isBeingDismissed, !modal.isBeingPresented else { return .cancelled }
            interactionResolved = false
            interactionCancelled = false
            interaction = UIPercentDrivenInteractiveTransition()
            interaction?.completionCurve = .easeOut
            modal.dismiss(animated: true)
            return .pending
        case .changed:
            interaction?.update(progress)
            animator?.follow(translation)
            return .pending
        case .ended, .cancelled, .failed:
            guard let interaction else { return .cancelled }
            let finish = pan.state == .ended && (translation.y > 120 || pan.velocity(in: modal.view).y > 800)
            interactionResolved = true
            interactionCancelled = !finish
            interaction.update(progress)
            animator?.follow(translation)
            let settleDuration = UIAccessibility.isReduceMotionEnabled ? 0.15 : 0.28
            animator?.settle(cancelled: !finish, duration: settleDuration)
            // Match the percent-driven backdrop's remaining duration to the image's spring.
            let duration = animator?.transitionDuration(using: nil) ?? 0.42
            interaction.completionSpeed = max(0.001, (finish ? 1 - progress : progress) * CGFloat(duration / settleDuration))
            if finish { interaction.finish() } else { interaction.cancel() }
            return finish ? .confirmed : .cancelled
        default:
            return .pending
        }
    }
}

@MainActor
private final class PhotoHeroAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    weak var modal: PhotoModalController?
    let presenting: Bool
    let interactive: Bool
    var onComplete: (Bool) -> Void = { _ in }
    private var imageView: UIImageView?
    private var darkeningView: UIView?
    private var startFrame = CGRect.zero
    private var targetFrame = CGRect.zero
    private var targetRadius: CGFloat = 0
    private var sourceDarkeningOpacity: CGFloat = 0
    private var hasSource = false
    private var viewportHeight: CGFloat = 1
    private var transitionState: PhotoHeroTransitionState
    private var complete: ((Bool?) -> Void)?
    private var watchdog: DispatchWorkItem?

    init(modal: PhotoModalController?, presenting: Bool, interactive: Bool) {
        self.modal = modal; self.presenting = presenting; self.interactive = interactive
        transitionState = PhotoHeroTransitionState(interactive: interactive)
    }
    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0.15 : 0.42
    }
    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let modal, let item = modal.selectedItem else {
            context.completeTransition(false)
            return
        }
        let container = context.containerView
        let bounds = container.bounds
        viewportHeight = bounds.height
        if presenting {
            modal.view.frame = context.finalFrame(for: modal)
            // Keep the newly installed modal out of a source-window fallback capture.
            modal.view.alpha = 0
            container.addSubview(modal.view)
            modal.view.layoutIfNeeded()
        }
        let window = container.window ?? modal.presentingViewController?.view.window
        let source = window.flatMap { modal.sourceState.source(for: item, in: $0, capture: presenting) }
        let pageImage = modal.pager?.currentPage?.transitionImage
        let image = pageImage ?? source?.image
        let imageIncludesDarkening = pageImage == nil && source?.imageIncludesDarkening == true
        sourceDarkeningOpacity = source?.darkeningOpacity ?? 0
        let backdrop = UIView(frame: bounds)
        backdrop.backgroundColor = .black
        container.addSubview(backdrop)
        let snapshot = UIImageView(image: image)
        snapshot.contentMode = .scaleAspectFill
        snapshot.clipsToBounds = true
        // UIKit scrubs the transition container's layer clock. Keep the finger-driven
        // image outside that clock so the release spring can settle independently.
        let imageContainer: UIView = interactive ? (window as UIView? ?? container) : container
        imageContainer.addSubview(snapshot)
        self.imageView = snapshot
        let containerFullFrame = modal.pager?.currentPage?.imageFrame(in: container)
            ?? fittedFrame(image?.size ?? bounds.size, in: bounds)
        let fullFrame = imageContainer.convert(containerFullFrame, from: container)
        let sourceFrame = source.flatMap { source in window.map { imageContainer.convert(source.frame, from: $0) } }
        hasSource = sourceFrame != nil
        if presenting {
            startFrame = sourceFrame ?? fullFrame.insetBy(dx: fullFrame.width * 0.04, dy: fullFrame.height * 0.04)
            targetFrame = fullFrame
            snapshot.layer.cornerRadius = source?.radius ?? 0
        } else {
            startFrame = fullFrame
            targetFrame = sourceFrame ?? fullFrame.insetBy(dx: fullFrame.width * 0.07, dy: fullFrame.height * 0.07)
            targetRadius = source?.radius ?? 0
        }
        snapshot.frame = startFrame
        snapshot.alpha = image == nil ? 0 : 1
        let darkening = UIView(frame: snapshot.bounds)
        darkening.backgroundColor = .black
        darkening.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        darkening.alpha = presenting && !imageIncludesDarkening ? sourceDarkeningOpacity : 0
        snapshot.addSubview(darkening)
        darkeningView = darkening
        backdrop.alpha = presenting ? 0 : 1
        // Only controls remain in this transparent host while the Hero owns the image.
        modal.pager?.view.alpha = 0
        modal.view.backgroundColor = .clear
        modal.view.alpha = presenting ? 0 : 1
        container.bringSubviewToFront(modal.view)
        let duration = transitionDuration(using: context)
        let animations = {
            backdrop.alpha = self.presenting ? 1 : 0
            modal.view.alpha = self.presenting ? 1 : 0
            if !self.interactive {
                snapshot.frame = self.targetFrame
                snapshot.layer.cornerRadius = self.presenting ? 0 : self.targetRadius
                darkening.alpha = self.presenting ? 0 : self.sourceDarkeningOpacity
                if !self.presenting && !self.hasSource { snapshot.alpha = 0 }
            }
        }
        complete = { [weak self] forcedCancellation in
            guard let self else { return }
            let cancelled = forcedCancellation ?? context.transitionWasCancelled
            // Keep the final image/backdrop in place through UIKit's hierarchy handoff.
            // A successful dismissal must not reveal the departing full-screen viewer again.
            let modalRemainsVisible = self.presenting ? !cancelled : cancelled
            UIView.performWithoutAnimation {
                if modalRemainsVisible {
                    modal.view.backgroundColor = .black
                    modal.pager?.view.alpha = 1
                    modal.view.alpha = 1
                }
                context.completeTransition(!cancelled)
            }
            snapshot.removeFromSuperview()
            backdrop.removeFromSuperview()
            self.imageView = nil
            self.darkeningView = nil
            self.watchdog?.cancel()
            self.watchdog = nil
            self.onComplete(cancelled)
        }
        let completion: (Bool) -> Void = { _ in
            self.finishBackdrop()
        }
        if interactive {
            UIView.animate(withDuration: duration, delay: 0, options: [.curveLinear],
                           animations: animations, completion: completion)
        } else {
            UIView.animate(withDuration: duration, delay: 0, usingSpringWithDamping: 0.9,
                           initialSpringVelocity: 0, options: [.beginFromCurrentState],
                           animations: animations, completion: completion)
        }
        if !interactive { scheduleWatchdog(after: duration + 1) }
    }

    func follow(_ translation: CGPoint) {
        guard let imageView else { return }
        // No source-directed interpolation during the gesture: image center follows the finger.
        imageView.frame = PhotoHeroGeometry.draggedFrame(startFrame, translation: translation, viewportHeight: viewportHeight)
    }

    func settle(cancelled: Bool, duration: TimeInterval) {
        transitionState.beginSettle(cancelled: cancelled)
        guard let imageView else { finishSettle(); return }
        let destination = cancelled ? startFrame : (hasSource ? targetFrame :
            imageView.frame.insetBy(dx: imageView.frame.width * 0.07, dy: imageView.frame.height * 0.07))
        UIView.animate(withDuration: duration, delay: 0, usingSpringWithDamping: 0.95,
                       initialSpringVelocity: 0, options: [.beginFromCurrentState]) {
            imageView.frame = destination
            imageView.layer.cornerRadius = cancelled ? 0 : self.targetRadius
            imageView.alpha = !cancelled && !self.hasSource ? 0 : 1
            self.darkeningView?.alpha = cancelled ? 0 : self.sourceDarkeningOpacity
        } completion: { _ in
            self.finishSettle()
        }
        scheduleWatchdog(after: duration + 1)
    }

    func interrupt(cancelled: Bool) {
        guard transitionState.forceFinish(defaultCancellation: cancelled),
              let complete else { return }
        imageView?.layer.removeAllAnimations()
        darkeningView?.layer.removeAllAnimations()
        self.complete = nil
        complete(transitionState.finalCancellation)
    }

    private func finishBackdrop() {
        guard transitionState.markBackdropCompleted(), let complete else { return }
        self.complete = nil
        complete(transitionState.finalCancellation)
    }

    private func finishSettle() {
        guard transitionState.markSettleCompleted(), let complete else { return }
        self.complete = nil
        complete(transitionState.finalCancellation)
    }

    private func scheduleWatchdog(after delay: TimeInterval) {
        watchdog?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.interrupt(cancelled: PhotoHeroWatchdogPolicy.defaultCancellation(presenting: self.presenting))
        }
        watchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func fittedFrame(_ image: CGSize, in bounds: CGRect) -> CGRect {
        let layout = PhotoZoomLayout(image: image, viewport: bounds.size)
        let size = CGSize(width: image.width * layout.minimumScale, height: image.height * layout.minimumScale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.minY + max(0, (bounds.height - size.height) / 2),
                      width: size.width, height: size.height)
    }
}
